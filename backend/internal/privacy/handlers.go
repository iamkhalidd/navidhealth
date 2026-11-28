package privacy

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

// Routes mounts the access log, exports and account deletion.
func (s *Service) Routes(r chi.Router, requireAuth func(http.Handler) http.Handler) {
	r.Group(func(r chi.Router) {
		r.Use(requireAuth)

		p := r.With(auth.RequireRole("patient"))
		p.Get("/me/access-log", httpx.Handle(s.handleAccessLog))
		p.Get("/me/exports", httpx.Handle(s.handleExports))
		p.With(ratelimit.New(10, time.Hour).Middleware).Post("/me/exports", httpx.Handle(s.handleRequestExport))
		p.With(ratelimit.New(30, time.Hour).Middleware).Get("/me/exports/{id}/download", s.handleDownload)

		p.Get("/me/delete", httpx.Handle(s.handleDeletion))
		p.With(ratelimit.New(5, time.Hour).Middleware).Post("/me/delete/code", httpx.Handle(s.handleDeleteCode))
		p.With(ratelimit.New(10, time.Hour).Middleware).Post("/me/delete", httpx.Handle(s.handleDelete))
		p.With(ratelimit.New(10, time.Hour).Middleware).Post("/me/delete/undo", httpx.Handle(s.handleKeep))

		// Booking already mounts /d, so this uses the full path.
		r.With(auth.RequireRole("doctor")).Get("/d/audit", httpx.Handle(s.handleAudit))
	})
}

func userOf(r *http.Request) string { return auth.ClaimsFrom(r.Context()).UserID() }

func peerIP(r *http.Request) netip.Addr {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	a, _ := netip.ParseAddr(host)
	return a.Unmap()
}

func (s *Service) handleAccessLog(w http.ResponseWriter, r *http.Request) error {
	page, err := s.AccessLog(r.Context(), userOf(r), r.URL.Query().Get("patient_id"), r.URL.Query().Get("before"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, page)
	return nil
}

func (s *Service) handleAudit(w http.ResponseWriter, r *http.Request) error {
	page, err := s.DoctorAudit(r.Context(), userOf(r), r.URL.Query().Get("before"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, page)
	return nil
}

func (s *Service) handleExports(w http.ResponseWriter, r *http.Request) error {
	list, err := s.Exports(r.Context(), userOf(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"exports": list})
	return nil
}

func (s *Service) handleRequestExport(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Format    string `json:"format"`
		PatientID string `json:"patient_id"`
	}
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	x, err := s.RequestExport(r.Context(), userOf(r), in.Format, in.PatientID)
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusAccepted, x)
	return nil
}

// handleDownload sends the file itself, not JSON.
func (s *Service) handleDownload(w http.ResponseWriter, r *http.Request) {
	f, err := s.Download(r.Context(), userOf(r), chi.URLParam(r, "id"), peerIP(r))
	if err != nil {
		httpx.Fail(w, r, err)
		return
	}
	h := w.Header()
	h.Set("Content-Type", f.Mime)
	h.Set("Content-Length", strconv.Itoa(len(f.Data)))
	h.Set("Content-Disposition", `attachment; filename="`+f.Name+`"`)
	h.Set("Cache-Control", "no-store")
	h.Set("X-Content-Type-Options", "nosniff")
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(f.Data)
}

func (s *Service) handleDeletion(w http.ResponseWriter, r *http.Request) error {
	d, err := s.DeletionStatus(r.Context(), userOf(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, d)
	return nil
}

func (s *Service) handleDeleteCode(w http.ResponseWriter, r *http.Request) error {
	sent, err := s.SendDeleteCode(r.Context(), userOf(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, sent)
	return nil
}

func (s *Service) handleDelete(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Code string `json:"code"`
	}
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	c := auth.ClaimsFrom(r.Context())
	d, err := s.RequestDeletion(r.Context(), c.UserID(), c.SessionID, in.Code)
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, d)
	return nil
}

func (s *Service) handleKeep(w http.ResponseWriter, r *http.Request) error {
	d, err := s.KeepAccount(r.Context(), userOf(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, d)
	return nil
}
