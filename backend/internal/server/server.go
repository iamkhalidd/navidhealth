// Package server wires the routes and middleware together.
package server

import (
	"net/http"
	"net/netip"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/chi/v5/middleware"

	"github.com/navid/backend/internal/admin"
	"github.com/navid/backend/internal/auth"
	"github.com/navid/backend/internal/booking"
	"github.com/navid/backend/internal/clinical"
	"github.com/navid/backend/internal/health"
	"github.com/navid/backend/internal/messages"
	"github.com/navid/backend/internal/notify"
	"github.com/navid/backend/internal/payments"
	"github.com/navid/backend/internal/platform/httpx"
	"github.com/navid/backend/internal/platform/ratelimit"
	"github.com/navid/backend/internal/privacy"
	"github.com/navid/backend/internal/records"
)

type Deps struct {
	DB             health.Pinger
	Version        string
	CORSOrigins    []string
	TrustedProxies []netip.Prefix
	Auth           *auth.Service     // nil leaves out the sign-in routes (health-only tests)
	Booking        *booking.Service  // needs Auth
	Payments       *payments.Service // needs Auth
	Clinical       *clinical.Service // needs Auth
	Notify         *notify.Service   // needs Auth
	Messages       *messages.Service // needs Auth
	Records        *records.Service  // needs Auth
	Privacy        *privacy.Service  // needs Auth
	Admin          *admin.Service    // needs Auth
	Realtime       http.Handler      // the WebSocket hub; it checks tokens itself
}

// New returns the API's HTTP handler.
func New(d Deps) http.Handler {
	r := chi.NewRouter()
	r.Use(httpx.TrustedProxies(d.TrustedProxies)) // first, so logs and rate limits see the real IP
	r.Use(httpx.WithRequestID)
	r.Use(httpx.Logger)
	r.Use(httpx.Recover)
	r.Use(httpx.SecureHeaders)
	r.Use(httpx.CORS(d.CORSOrigins))
	r.Use(middleware.RequestSize(1 << 20)) // 1 MB; files go straight to storage

	r.NotFound(func(w http.ResponseWriter, r *http.Request) { httpx.Fail(w, r, httpx.ErrNotFound) })
	r.MethodNotAllowed(func(w http.ResponseWriter, r *http.Request) {
		httpx.Fail(w, r, httpx.NewError(http.StatusMethodNotAllowed, "method_not_allowed", "That action isn't allowed here."))
	})

	h := health.Handler{DB: d.DB, Version: d.Version}
	r.Get("/healthz", h.Live)
	r.Get("/readyz", h.Ready)

	r.Route("/v1", func(r chi.Router) {
		if d.Realtime != nil {
			r.Get("/ws", d.Realtime.ServeHTTP)
		}
		// Feature routes are added here as each area is built (see docs/api-plan.md).
		if d.Auth != nil {
			d.Auth.Routes(r, ratelimit.New(20, time.Minute).Middleware)
			if d.Booking != nil {
				d.Booking.Routes(r, d.Auth.RequireAuth)
			}
			if d.Payments != nil {
				d.Payments.Routes(r, d.Auth.RequireAuth)
			}
			if d.Clinical != nil {
				d.Clinical.Routes(r, d.Auth.RequireAuth)
			}
			if d.Notify != nil {
				d.Notify.Routes(r, d.Auth.RequireAuth)
			}
			if d.Messages != nil {
				d.Messages.Routes(r, d.Auth.RequireAuth)
			}
			if d.Records != nil {
				d.Records.Routes(r, d.Auth.RequireAuth)
			}
			if d.Privacy != nil {
				d.Privacy.Routes(r, d.Auth.RequireAuth)
			}
			if d.Admin != nil {
				d.Admin.Routes(r, d.Auth.RequireAuth)
			}
		}
	})
	return r
}
