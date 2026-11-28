package payments

import (
	"io"
	"net/http"

	"github.com/go-chi/chi/v5"

	"github.com/navid/backend/internal/auth"
	"github.com/navid/backend/internal/platform/httpx"
)

// Routes mounts the payment endpoints. The webhook is public; Paystack's
// signature is its check.
func (s *Service) Routes(r chi.Router, requireAuth func(http.Handler) http.Handler) {
	r.Post("/webhooks/paystack", s.handleWebhook)

	r.Group(func(r chi.Router) {
		r.Use(requireAuth)
		r.With(auth.RequireRole("patient")).Post("/consults/{id}/payments", httpx.Handle(s.handleStart))
		r.Get("/payments", httpx.Handle(s.handleList))
		r.Get("/payments/{id}", httpx.Handle(s.handleGet))
		r.Get("/payments/{id}/receipt", httpx.Handle(s.handleReceipt))
	})
}

func me(r *http.Request) string { return auth.ClaimsFrom(r.Context()).UserID() }

func (s *Service) handleStart(w http.ResponseWriter, r *http.Request) error {
	var in StartInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	p, created, err := s.Start(r.Context(), me(r), chi.URLParam(r, "id"), in)
	if err != nil {
		return err
	}
	status := http.StatusOK
	if created {
		status = http.StatusCreated
	}
	httpx.JSON(w, status, p)
	return nil
}

func (s *Service) handleGet(w http.ResponseWriter, r *http.Request) error {
	p, err := s.Get(r.Context(), me(r), chi.URLParam(r, "id"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, p)
	return nil
}

func (s *Service) handleList(w http.ResponseWriter, r *http.Request) error {
	ps, err := s.List(r.Context(), me(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"payments": ps})
	return nil
}

func (s *Service) handleReceipt(w http.ResponseWriter, r *http.Request) error {
	rc, err := s.Receipt(r.Context(), me(r), chi.URLParam(r, "id"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, rc)
	return nil
}

func (s *Service) handleWebhook(w http.ResponseWriter, r *http.Request) {
	body, err := io.ReadAll(io.LimitReader(r.Body, 1<<20))
	if err != nil {
		w.WriteHeader(http.StatusBadRequest)
		return
	}
	if err := s.Webhook(r.Context(), body, r.Header.Get("X-Paystack-Signature")); err != nil {
		httpx.Fail(w, r, err)
		return
	}
	w.WriteHeader(http.StatusOK)
}
