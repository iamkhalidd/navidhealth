package admin

import (
	"bytes"
	"net"
	"net/http"
	"net/netip"
	"time"

	"github.com/go-chi/chi/v5"

	"github.com/navid/backend/internal/auth"
	"github.com/navid/backend/internal/platform/httpx"
	"github.com/navid/backend/internal/platform/ratelimit"
)

// Routes mounts the admin console under /admin. Admin role, then an
// authenticator app, on every route.
func (s *Service) Routes(r chi.Router, requireAuth func(http.Handler) http.Handler) {
	r.Route("/admin", func(r chi.Router) {
		r.Use(requireAuth, auth.RequireRole("admin"), s.requireTOTP, noStore)

		r.Get("/overview", httpx.Handle(s.handleOverview))

		r.Get("/doctors", httpx.Handle(s.handleApplicants))
		r.With(ratelimit.New(120, time.Hour).Middleware).Post("/doctors/{id}/review", httpx.Handle(s.handleReview))

		r.Get("/partners", httpx.Handle(s.handlePartners))
		r.With(ratelimit.New(60, time.Hour).Middleware).Post("/partners", httpx.Handle(s.handleAddPartner))
		r.With(ratelimit.New(240, time.Hour).Middleware).Patch("/partners/{id}", httpx.Handle(s.handleUpdatePartner))

		r.Get("/support", httpx.Handle(s.handleTickets))
		r.Get("/support/{id}", httpx.Handle(s.handleTicket))
		r.With(ratelimit.New(300, time.Hour).Middleware).Post("/support/{id}/reply", httpx.Handle(s.handleReply))
		r.With(ratelimit.New(300, time.Hour).Middleware).Patch("/support/{id}", httpx.Handle(s.handleUpdateTicket))

		r.Get("/refunds", httpx.Handle(s.handleRefunds))
		money := r.With(ratelimit.New(60, time.Hour).Middleware)
		money.Post("/refunds", httpx.Handle(s.handleRequestRefund))
		money.Post("/refunds/{id}/approve", httpx.Handle(s.handleApproveRefund))
		money.Post("/refunds/{id}/reject", httpx.Handle(s.handleRejectRefund))

		r.Get("/audit", s.handleAudit)
	})
}

func (s *Service) requireTOTP(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if err := s.hasTOTP(r.Context(), userOf(r)); err != nil {
			httpx.Fail(w, r, err)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func noStore(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		next.ServeHTTP(w, r)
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

func (s *Service) handleOverview(w http.ResponseWriter, r *http.Request) error {
	o, err := s.Overview(r.Context(), r.URL.Query().Get("period"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, o)
	return nil
}

func (s *Service) handleApplicants(w http.ResponseWriter, r *http.Request) error {
	list, err := s.Applicants(r.Context(), userOf(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, list)
	return nil
}

func (s *Service) handleReview(w http.ResponseWriter, r *http.Request) error {
	var in ReviewInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	out, err := s.Review(r.Context(), userOf(r), chi.URLParam(r, "id"), in, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, out)
	return nil
}

func (s *Service) handlePartners(w http.ResponseWriter, r *http.Request) error {
	list, err := s.Partners(r.Context(), r.URL.Query().Get("type"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"partners": list, "requirements": Requirements})
	return nil
}

func (s *Service) handleAddPartner(w http.ResponseWriter, r *http.Request) error {
	var in NewPartner
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	p, err := s.AddPartner(r.Context(), userOf(r), in, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusCreated, p)
	return nil
}

func (s *Service) handleUpdatePartner(w http.ResponseWriter, r *http.Request) error {
	var in PartnerChange
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	p, err := s.UpdatePartner(r.Context(), userOf(r), chi.URLParam(r, "id"), in, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, p)
	return nil
}

func (s *Service) handleTickets(w http.ResponseWriter, r *http.Request) error {
	q := r.URL.Query()
	list, err := s.Tickets(r.Context(), q.Get("filter"), q.Get("status"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"tickets": list})
	return nil
}

func (s *Service) handleTicket(w http.ResponseWriter, r *http.Request) error {
	t, err := s.Ticket(r.Context(), userOf(r), chi.URLParam(r, "id"), peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, t)
	return nil
}

func (s *Service) handleReply(w http.ResponseWriter, r *http.Request) error {
	var in ReplyInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	m, err := s.Reply(r.Context(), userOf(r), chi.URLParam(r, "id"), in, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusCreated, m)
	return nil
}

func (s *Service) handleUpdateTicket(w http.ResponseWriter, r *http.Request) error {
	var in TicketChange
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	t, err := s.UpdateTicket(r.Context(), userOf(r), chi.URLParam(r, "id"), in, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, t)
	return nil
}

func (s *Service) handleRefunds(w http.ResponseWriter, r *http.Request) error {
	list, err := s.Refunds(r.Context(), r.URL.Query().Get("status"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"refunds": list, "second_admin_over_kobo": secondAdminOver})
	return nil
}

func (s *Service) handleRequestRefund(w http.ResponseWriter, r *http.Request) error {
	var in NewRefund
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	x, err := s.RequestRefund(r.Context(), userOf(r), in, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusCreated, x)
	return nil
}

func (s *Service) handleApproveRefund(w http.ResponseWriter, r *http.Request) error {
	x, err := s.ApproveRefund(r.Context(), userOf(r), chi.URLParam(r, "id"), peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, x)
	return nil
}

func (s *Service) handleRejectRefund(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Reason string `json:"reason"`
	}
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	x, err := s.RejectRefund(r.Context(), userOf(r), chi.URLParam(r, "id"), in.Reason, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, x)
	return nil
}

// handleAudit sends a page of JSON, or the whole filtered log as CSV with ?format=csv.
func (s *Service) handleAudit(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	f := AuditFilter{Before: q.Get("before"), ActorID: q.Get("actor_id"), PatientID: q.Get("patient"),
		Area: q.Get("area"), Action: q.Get("action"), From: q.Get("from"), To: q.Get("to")}
	switch q.Get("format") {
	case "", "json":
		page, err := s.Audit(r.Context(), userOf(r), f, peerIP(r))
		if err != nil {
			httpx.Fail(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, page)
	case "csv":
		var buf bytes.Buffer
		if _, err := s.AuditCSV(r.Context(), userOf(r), f, peerIP(r), &buf); err != nil {
			httpx.Fail(w, r, err)
			return
		}
		h := w.Header()
		h.Set("Content-Type", "text/csv; charset=utf-8")
		h.Set("Content-Disposition", `attachment; filename="navid-access-log-`+s.now().In(lagos).Format("2006-01-02")+`.csv"`)
		h.Set("X-Content-Type-Options", "nosniff")
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write(buf.Bytes())
	default:
		httpx.Fail(w, r, bad("bad_format", "Choose json or csv."))
	}
}
