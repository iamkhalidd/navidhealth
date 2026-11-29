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
	// Where Paystack's page sends the patient after paying. The app closes
	// the page before it loads; a browser tab shows this note.
	r.Get("/payments/return", handleReturn)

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

const returnPage = `<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Navid payment</title>
<style>body{font-family:system-ui,sans-serif;background:#F4F6F2;color:#0C2016;display:grid;place-items:center;min-height:100vh;margin:0}
main{background:#fff;border-radius:24px;padding:32px;max-width:340px;text-align:center}h1{font-size:20px;margin:0 0 8px}p{color:#5B6B60;margin:0}</style>
</head><body><main><h1>Thank you</h1><p>Go back to Navid. Your booking shows there as soon as your bank confirms the payment.</p></main></body></html>`

func handleReturn(w http.ResponseWriter, _ *http.Request) {
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'")
	_, _ = io.WriteString(w, returnPage)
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
