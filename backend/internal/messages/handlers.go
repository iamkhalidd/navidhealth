package messages

import (
	"net"
	"net/http"
	"net/netip"
	"strconv"
	"time"

	"github.com/go-chi/chi/v5"

	"github.com/navid/backend/internal/auth"
	"github.com/navid/backend/internal/platform/httpx"
	"github.com/navid/backend/internal/platform/ratelimit"
)

// Routes mounts chat for patients and doctors.
func (s *Service) Routes(r chi.Router, requireAuth func(http.Handler) http.Handler) {
	r.Group(func(r chi.Router) {
		r.Use(requireAuth)
		r.Use(auth.RequireRole("patient", "doctor"))
		r.Get("/consults/{id}/conversation", httpx.Handle(s.handleForConsult))
		r.Post("/consults/{id}/conversation", httpx.Handle(s.handleForConsult))
		r.Get("/conversations", httpx.Handle(s.handleList))
		r.Get("/conversations/{id}", httpx.Handle(s.handleGet))
		r.Get("/conversations/{id}/messages", httpx.Handle(s.handleMessages))
		r.With(ratelimit.New(60, time.Minute).Middleware).
			Post("/conversations/{id}/messages", httpx.Handle(s.handleSend))
		r.Post("/conversations/{id}/read", httpx.Handle(s.handleRead))
	})
}

func who(r *http.Request) (string, string) {
	c := auth.ClaimsFrom(r.Context())
	return c.UserID(), c.Role
}

func peerIP(r *http.Request) netip.Addr {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	a, _ := netip.ParseAddr(host)
	return a.Unmap()
}

func (s *Service) handleForConsult(w http.ResponseWriter, r *http.Request) error {
	u, role := who(r)
	c, err := s.ForConsult(r.Context(), u, role, chi.URLParam(r, "id"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, c)
	return nil
}

func (s *Service) handleList(w http.ResponseWriter, r *http.Request) error {
	u, _ := who(r)
	list, err := s.List(r.Context(), u)
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"conversations": list})
	return nil
}

func (s *Service) handleGet(w http.ResponseWriter, r *http.Request) error {
	u, _ := who(r)
	c, err := s.Get(r.Context(), u, chi.URLParam(r, "id"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, c)
	return nil
}

func (s *Service) handleMessages(w http.ResponseWriter, r *http.Request) error {
	u, role := who(r)
	q := r.URL.Query()
	limit, _ := strconv.Atoi(q.Get("limit"))
	p, err := s.Messages(r.Context(), u, role, chi.URLParam(r, "id"), limit, q.Get("cursor"), peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, p)
	return nil
}

func (s *Service) handleSend(w http.ResponseWriter, r *http.Request) error {
	u, _ := who(r)
	var in SendInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	m, created, err := s.Send(r.Context(), u, chi.URLParam(r, "id"), in)
	if err != nil {
		return err
	}
	status := http.StatusOK
	if created {
		status = http.StatusCreated
	}
	httpx.JSON(w, status, m)
	return nil
}

func (s *Service) handleRead(w http.ResponseWriter, r *http.Request) error {
	u, _ := who(r)
	if err := s.Read(r.Context(), u, chi.URLParam(r, "id")); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}
