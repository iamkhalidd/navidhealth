package admin

import (
	"bytes"
	"context"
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
	// Joining from an invite link happens before the new admin can sign in.
	join := ratelimit.New(30, time.Hour).Middleware
	r.With(join).Post("/admin-invite/check", httpx.Handle(s.handleCheckInvite))
	r.With(join).Post("/admin-invite/accept", httpx.Handle(s.handleAcceptInvite))

	r.Route("/admin", func(r chi.Router) {
		r.Use(requireAuth, auth.RequireRole("admin"), s.requireTOTP, noStore)
		limit := func(n int) func(http.Handler) http.Handler { return ratelimit.New(n, time.Hour).Middleware }

		r.Get("/me", httpx.Handle(s.handleMe))
		r.Get("/roles", httpx.Handle(func(w http.ResponseWriter, _ *http.Request) error {
			httpx.JSON(w, http.StatusOK, map[string]any{"roles": Roles})
			return nil
		}))
		r.With(limit(20)).Post("/me/password", httpx.Handle(s.handleChangePassword))
		r.With(limit(60)).Post("/me/sign-out-others", httpx.Handle(s.handleSignOutOthers))

		r.With(need(PermOverview)).Get("/overview", httpx.Handle(s.handleOverview))

		r.With(need(PermDoctors)).Get("/doctors", httpx.Handle(s.handleApplicants))
		r.With(need(PermDoctors), limit(120)).Post("/doctors/{id}/review", httpx.Handle(s.handleReview))
		r.With(need(PermDoctors)).Get("/doctors/all", httpx.Handle(s.handleDoctors))
		r.With(need(PermDoctors), limit(600)).Get("/doctors/{id}", httpx.Handle(s.handleDoctor))
		r.With(need(PermDoctors), limit(60)).Post("/doctors/{id}/suspend", httpx.Handle(s.handleSuspendDoctor))
		r.With(need(PermDoctors), limit(60)).Post("/doctors/{id}/reinstate", httpx.Handle(s.handleReinstateDoctor))

		r.Route("/patients", func(r chi.Router) {
			r.Use(need(PermPatients))
			r.With(limit(600)).Get("/", httpx.Handle(s.handlePatients))
			r.With(limit(600)).Get("/{id}", httpx.Handle(s.handlePatient))
			w := r.With(limit(60))
			w.Post("/{id}/suspend", httpx.Handle(s.handleSuspendPatient))
			w.Post("/{id}/reactivate", httpx.Handle(s.handleReactivatePatient))
			w.Post("/{id}/sign-out", httpx.Handle(s.handleSignOutPatient))
		})

		r.Route("/consults", func(r chi.Router) {
			r.Use(need(PermConsults))
			r.With(limit(600)).Get("/", httpx.Handle(s.handleConsults))
			r.With(limit(600)).Get("/{id}", httpx.Handle(s.handleConsult))
			r.With(limit(60)).Post("/{id}/cancel", httpx.Handle(s.handleCancelConsult))
		})
		r.With(need(PermPayments), limit(300)).Get("/payments", s.handlePayments)

		r.With(need(PermSettings)).Get("/settings", httpx.Handle(s.handleSettings))
		r.With(need(PermSettings), limit(60)).Patch("/settings", httpx.Handle(s.handleUpdateSettings))
		r.With(need(PermAnnounce)).Get("/announcements", httpx.Handle(s.handleAnnouncements))
		r.With(need(PermAnnounce), limit(10)).Post("/announcements", httpx.Handle(s.handleSendAnnouncement))

		r.With(need(PermPartners)).Get("/partners", httpx.Handle(s.handlePartners))
		r.With(need(PermPartners), limit(60)).Post("/partners", httpx.Handle(s.handleAddPartner))
		r.With(need(PermPartners), limit(240)).Patch("/partners/{id}", httpx.Handle(s.handleUpdatePartner))

		r.With(need(PermSupport)).Get("/support", httpx.Handle(s.handleTickets))
		r.With(need(PermSupport)).Get("/support/{id}", httpx.Handle(s.handleTicket))
		r.With(need(PermSupport), limit(300)).Post("/support/{id}/reply", httpx.Handle(s.handleReply))
		r.With(need(PermSupport), limit(300)).Patch("/support/{id}", httpx.Handle(s.handleUpdateTicket))

		r.With(need(PermRefunds)).Get("/refunds", httpx.Handle(s.handleRefunds))
		r.With(need(PermRefundRequest), limit(60)).Post("/refunds", httpx.Handle(s.handleRequestRefund))
		r.With(need(PermRefundDecide), limit(60)).Post("/refunds/{id}/approve", httpx.Handle(s.handleApproveRefund))
		r.With(need(PermRefundDecide), limit(60)).Post("/refunds/{id}/reject", httpx.Handle(s.handleRejectRefund))

		r.With(need(PermAudit)).Get("/audit", s.handleAudit)

		r.Route("/staff", func(r chi.Router) {
			r.Use(need(PermStaff))
			r.Get("/", httpx.Handle(s.handleStaff))
			r.With(limit(60)).Post("/", httpx.Handle(s.handleAddStaff))
			w := r.With(limit(120))
			w.Patch("/{id}", httpx.Handle(s.handleSetRole))
			w.Post("/{id}/invite", httpx.Handle(s.handleResendInvite))
			w.Post("/{id}/disable", httpx.Handle(s.handleDisable))
			w.Post("/{id}/enable", httpx.Handle(s.handleEnable))
			w.Post("/{id}/reset-authenticator", httpx.Handle(s.handleResetAuthenticator))
		})
	})
}

// requireTOTP lets in active admins with an authenticator app, and puts
// their admin role on the request for need.
func (s *Service) requireTOTP(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		role, err := s.hasTOTP(r.Context(), userOf(r))
		if err != nil {
			httpx.Fail(w, r, err)
			return
		}
		next.ServeHTTP(w, r.WithContext(context.WithValue(r.Context(), roleKey{}, role)))
	})
}

// need refuses admins whose role doesn't include perm.
func need(perm string) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if !Can(roleFrom(r.Context()), perm) {
				httpx.Fail(w, r, errForbidden)
				return
			}
			next.ServeHTTP(w, r)
		})
	}
}

func sessionOf(r *http.Request) string { return auth.ClaimsFrom(r.Context()).SessionID }

func (s *Service) handleMe(w http.ResponseWriter, r *http.Request) error {
	m, err := s.Me(r.Context(), userOf(r), sessionOf(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, m)
	return nil
}

func (s *Service) handleChangePassword(w http.ResponseWriter, r *http.Request) error {
	var in PasswordChange
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	if err := s.ChangePassword(r.Context(), userOf(r), sessionOf(r), in, peerIP(r)); err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"ok": true})
	return nil
}

func (s *Service) handleSignOutOthers(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		SessionID string `json:"session_id"` // just this one; empty means all others
	}
	if r.ContentLength != 0 {
		if err := httpx.Decode(r, &in); err != nil {
			return err
		}
	}
	n, err := s.EndSessions(r.Context(), userOf(r), sessionOf(r), in.SessionID, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"ended": n})
	return nil
}

func (s *Service) handleStaff(w http.ResponseWriter, r *http.Request) error {
	list, err := s.Staff(r.Context(), userOf(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"staff": list, "roles": Roles})
	return nil
}

func (s *Service) handleAddStaff(w http.ResponseWriter, r *http.Request) error {
	var in NewStaff
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	inv, err := s.AddStaff(r.Context(), userOf(r), in, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusCreated, inv)
	return nil
}

func (s *Service) handleSetRole(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Role string `json:"role"`
	}
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	m, err := s.SetRole(r.Context(), userOf(r), chi.URLParam(r, "id"), in.Role, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, m)
	return nil
}

func (s *Service) handleResendInvite(w http.ResponseWriter, r *http.Request) error {
	inv, err := s.ResendInvite(r.Context(), userOf(r), chi.URLParam(r, "id"), peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, inv)
	return nil
}

func (s *Service) handleDisable(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Reason string `json:"reason"`
	}
	if r.ContentLength != 0 {
		if err := httpx.Decode(r, &in); err != nil {
			return err
		}
	}
	m, err := s.Disable(r.Context(), userOf(r), chi.URLParam(r, "id"), in.Reason, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"staff": m, "removed": m == nil})
	return nil
}

func (s *Service) handleEnable(w http.ResponseWriter, r *http.Request) error {
	m, err := s.Enable(r.Context(), userOf(r), chi.URLParam(r, "id"), peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, m)
	return nil
}

func (s *Service) handleResetAuthenticator(w http.ResponseWriter, r *http.Request) error {
	m, err := s.ResetAuthenticator(r.Context(), userOf(r), chi.URLParam(r, "id"), peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, m)
	return nil
}

type inviteBody struct {
	Token    string `json:"token"`
	Password string `json:"password"`
}

func (s *Service) handleCheckInvite(w http.ResponseWriter, r *http.Request) error {
	var in inviteBody
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	info, err := s.CheckInvite(r.Context(), in.Token)
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, info)
	return nil
}

func (s *Service) handleAcceptInvite(w http.ResponseWriter, r *http.Request) error {
	var in inviteBody
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	info, err := s.AcceptInvite(r.Context(), in.Token, in.Password, peerIP(r))
	if err != nil {
		return err
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, http.StatusOK, info)
	return nil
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

// ---------- doctor and patient accounts ----------

func reasonOf(r *http.Request) (string, error) {
	var in struct {
		Reason string `json:"reason"`
	}
	if r.ContentLength != 0 {
		if err := httpx.Decode(r, &in); err != nil {
			return "", err
		}
	}
	return in.Reason, nil
}

func (s *Service) handleDoctors(w http.ResponseWriter, r *http.Request) error {
	q := r.URL.Query()
	list, err := s.Doctors(r.Context(), q.Get("status"), q.Get("q"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"doctors": list})
	return nil
}

func (s *Service) handleDoctor(w http.ResponseWriter, r *http.Request) error {
	d, err := s.Doctor(r.Context(), userOf(r), chi.URLParam(r, "id"), peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, d)
	return nil
}

func (s *Service) handleSuspendDoctor(w http.ResponseWriter, r *http.Request) error {
	reason, err := reasonOf(r)
	if err != nil {
		return err
	}
	out, err := s.SuspendDoctor(r.Context(), userOf(r), chi.URLParam(r, "id"), reason, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, out)
	return nil
}

func (s *Service) handleReinstateDoctor(w http.ResponseWriter, r *http.Request) error {
	reason, err := reasonOf(r)
	if err != nil {
		return err
	}
	out, err := s.ReinstateDoctor(r.Context(), userOf(r), chi.URLParam(r, "id"), reason, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, out)
	return nil
}

func (s *Service) handlePatients(w http.ResponseWriter, r *http.Request) error {
	list, err := s.Patients(r.Context(), r.URL.Query().Get("q"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"patients": list})
	return nil
}

func (s *Service) handlePatient(w http.ResponseWriter, r *http.Request) error {
	p, err := s.Patient(r.Context(), userOf(r), chi.URLParam(r, "id"), peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, p)
	return nil
}

func (s *Service) handleSuspendPatient(w http.ResponseWriter, r *http.Request) error {
	reason, err := reasonOf(r)
	if err != nil {
		return err
	}
	p, err := s.SuspendPatient(r.Context(), userOf(r), chi.URLParam(r, "id"), reason, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, p)
	return nil
}

func (s *Service) handleReactivatePatient(w http.ResponseWriter, r *http.Request) error {
	reason, err := reasonOf(r)
	if err != nil {
		return err
	}
	p, err := s.ReactivatePatient(r.Context(), userOf(r), chi.URLParam(r, "id"), reason, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, p)
	return nil
}

func (s *Service) handleSignOutPatient(w http.ResponseWriter, r *http.Request) error {
	p, err := s.SignOutPatient(r.Context(), userOf(r), chi.URLParam(r, "id"), peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, p)
	return nil
}

// ---------- consults and payments ----------

func (s *Service) handleConsults(w http.ResponseWriter, r *http.Request) error {
	q := r.URL.Query()
	list, err := s.Consults(r.Context(), ConsultFilter{View: q.Get("view"), Q: q.Get("q"),
		DoctorID: q.Get("doctor"), PatientID: q.Get("patient")})
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"consults": list})
	return nil
}

func (s *Service) handleConsult(w http.ResponseWriter, r *http.Request) error {
	c, err := s.Consult(r.Context(), userOf(r), chi.URLParam(r, "id"), peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, c)
	return nil
}

func (s *Service) handleCancelConsult(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Reason string `json:"reason"`
		Refund bool   `json:"refund"`
	}
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	c, err := s.CancelConsult(r.Context(), userOf(r), roleFrom(r.Context()), chi.URLParam(r, "id"), in.Reason, in.Refund, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, c)
	return nil
}

func (s *Service) handlePayments(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	f := PaymentFilter{Status: q.Get("status"), Q: q.Get("q"), From: q.Get("from"), To: q.Get("to")}
	switch q.Get("format") {
	case "", "json":
		list, err := s.Payments(r.Context(), f)
		if err != nil {
			httpx.Fail(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, list)
	case "csv":
		var buf bytes.Buffer
		if err := s.PaymentsCSV(r.Context(), userOf(r), f, peerIP(r), &buf); err != nil {
			httpx.Fail(w, r, err)
			return
		}
		h := w.Header()
		h.Set("Content-Type", "text/csv; charset=utf-8")
		h.Set("Content-Disposition", `attachment; filename="navid-payments-`+s.now().In(lagos).Format("2006-01-02")+`.csv"`)
		h.Set("X-Content-Type-Options", "nosniff")
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write(buf.Bytes())
	default:
		httpx.Fail(w, r, bad("bad_format", "Choose json or csv."))
	}
}

func (s *Service) handleSettings(w http.ResponseWriter, r *http.Request) error {
	out, err := s.Settings(r.Context())
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, out)
	return nil
}

func (s *Service) handleUpdateSettings(w http.ResponseWriter, r *http.Request) error {
	var in SettingsUpdate
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	out, err := s.UpdateSettings(r.Context(), userOf(r), in, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, out)
	return nil
}

func (s *Service) handleAnnouncements(w http.ResponseWriter, r *http.Request) error {
	out, err := s.Announcements(r.Context())
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, out)
	return nil
}

func (s *Service) handleSendAnnouncement(w http.ResponseWriter, r *http.Request) error {
	var in AnnouncementInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	out, err := s.SendAnnouncement(r.Context(), userOf(r), in, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusCreated, out)
	return nil
}
