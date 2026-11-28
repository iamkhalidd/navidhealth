package booking

import (
	"net"
	"net/http"
	"net/netip"
	"strconv"
	"time"

	"github.com/go-chi/chi/v5"

	"github.com/navid/backend/internal/auth"
	"github.com/navid/backend/internal/platform/httpx"
)

// Routes mounts the directory, booking and doctor-schedule endpoints.
// requireAuth is the auth service's middleware.
func (s *Service) Routes(r chi.Router, requireAuth func(http.Handler) http.Handler) {
	// Browsing doctors needs no account.
	r.Get("/doctors", httpx.Handle(s.handleListDoctors))
	r.Get("/doctors/{id}", httpx.Handle(s.handleGetDoctor))
	r.Get("/doctors/{id}/slots", httpx.Handle(s.handleSlots))
	r.Post("/triage", httpx.Handle(s.handleTriage))

	r.Group(func(r chi.Router) {
		r.Use(requireAuth)
		r.With(auth.RequireRole("patient")).Post("/consults", httpx.Handle(s.handleBook))
		r.Get("/consults", httpx.Handle(s.handleListConsults))
		r.Get("/consults/{id}", httpx.Handle(s.handleGetConsult))
		r.Get("/consults/{id}/cancel-quote", httpx.Handle(s.handleCancelQuote))
		r.Post("/consults/{id}/cancel", httpx.Handle(s.handleCancel))
		r.Post("/consults/{id}/reschedule", httpx.Handle(s.handleReschedule))
		r.Post("/consults/{id}/rating", httpx.Handle(s.handleRate))

		// The live consult.
		patient := r.With(auth.RequireRole("patient"))
		patient.Post("/consents", httpx.Handle(s.handleGiveConsent))
		patient.Get("/consents/current", httpx.Handle(s.handleCurrentConsent))
		patient.Post("/consults/{id}/join", httpx.Handle(s.handleJoin))
		patient.Post("/consults/{id}/recording", httpx.Handle(s.handleDecideRecording))
		doctor := r.With(auth.RequireRole("doctor"))
		doctor.Post("/consults/{id}/admit", httpx.Handle(s.handleAdmit))
		doctor.Post("/consults/{id}/recording-request", httpx.Handle(s.handleAskRecording))
		doctor.Post("/consults/{id}/end", httpx.Handle(s.handleEnd))
		doctor.Post("/consults/{id}/no-show", httpx.Handle(s.handleNoShow))

		r.Route("/d", func(r chi.Router) {
			r.Use(auth.RequireRole("doctor"))
			r.Get("/availability", httpx.Handle(s.handleGetHours))
			r.Put("/availability", httpx.Handle(s.handleSetHours))
			r.Post("/blocks", httpx.Handle(s.handleAddBlock))
			r.Delete("/blocks/{id}", httpx.Handle(s.handleRemoveBlock))
			r.Get("/schedule", httpx.Handle(s.handleSchedule))
			r.Get("/today", httpx.Handle(s.handleToday))
			r.Patch("/profile", httpx.Handle(s.handleDoctorProfile))
		})
	})
}

func me(r *http.Request) string { return auth.ClaimsFrom(r.Context()).UserID() }

func parseTime(v string) (time.Time, error) {
	if v == "" {
		return time.Time{}, nil
	}
	t, err := time.Parse(time.RFC3339, v)
	if err != nil {
		return time.Time{}, errBadTime
	}
	return t.UTC(), nil
}

func limitParam(r *http.Request) int {
	n, _ := strconv.Atoi(r.URL.Query().Get("limit"))
	return n
}

func (s *Service) handleListDoctors(w http.ResponseWriter, r *http.Request) error {
	q := r.URL.Query()
	page, err := s.ListDoctors(r.Context(), DoctorFilter{
		Q: q.Get("q"), Specialty: q.Get("specialty"), Mode: q.Get("mode"), Language: q.Get("language"),
		AvailableNow: q.Get("available_now") == "true", Limit: limitParam(r), Cursor: q.Get("cursor"),
	})
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, page)
	return nil
}

func (s *Service) handleGetDoctor(w http.ResponseWriter, r *http.Request) error {
	d, err := s.GetDoctor(r.Context(), chi.URLParam(r, "id"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, d)
	return nil
}

func (s *Service) handleSlots(w http.ResponseWriter, r *http.Request) error {
	q := r.URL.Query()
	from, err := parseTime(q.Get("from"))
	if err != nil {
		return err
	}
	to, err := parseTime(q.Get("to"))
	if err != nil {
		return err
	}
	slots, err := s.Slots(r.Context(), chi.URLParam(r, "id"), from, to, q.Get("mode"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"slots": slots})
	return nil
}

func (s *Service) handleTriage(w http.ResponseWriter, r *http.Request) error {
	var in Triage
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	res, err := CheckTriage(in)
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, res)
	return nil
}

func (s *Service) handleBook(w http.ResponseWriter, r *http.Request) error {
	var in BookInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	if in.Start.IsZero() {
		return errBadTime
	}
	c, created, err := s.Book(r.Context(), me(r), in)
	if err != nil {
		return err
	}
	status := http.StatusOK
	if created {
		status = http.StatusCreated
	}
	httpx.JSON(w, status, c)
	return nil
}

func (s *Service) handleListConsults(w http.ResponseWriter, r *http.Request) error {
	q := r.URL.Query()
	scope := q.Get("scope")
	if scope != "" && scope != "upcoming" && scope != "past" {
		return e(http.StatusBadRequest, "bad_scope", "Scope is upcoming or past.")
	}
	page, err := s.ListConsults(r.Context(), me(r), scope != "past", limitParam(r), q.Get("cursor"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, page)
	return nil
}

func (s *Service) handleGetConsult(w http.ResponseWriter, r *http.Request) error {
	c, err := s.GetConsult(r.Context(), me(r), chi.URLParam(r, "id"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, c)
	return nil
}

func (s *Service) handleCancelQuote(w http.ResponseWriter, r *http.Request) error {
	q, err := s.CancelQuote(r.Context(), me(r), chi.URLParam(r, "id"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, q)
	return nil
}

func (s *Service) handleCancel(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Reason string `json:"reason"`
	}
	if r.ContentLength != 0 {
		if err := httpx.Decode(r, &in); err != nil {
			return err
		}
	}
	q, err := s.Cancel(r.Context(), me(r), chi.URLParam(r, "id"), in.Reason)
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, q)
	return nil
}

func (s *Service) handleReschedule(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Start time.Time `json:"start"`
	}
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	if in.Start.IsZero() {
		return errBadTime
	}
	c, err := s.Reschedule(r.Context(), me(r), chi.URLParam(r, "id"), in.Start)
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, c)
	return nil
}

func (s *Service) handleRate(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Stars   int    `json:"stars"`
		Comment string `json:"comment"`
	}
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	if err := s.Rate(r.Context(), me(r), chi.URLParam(r, "id"), in.Stars, in.Comment); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

func (s *Service) handleGetHours(w http.ResponseWriter, r *http.Request) error {
	h, err := s.Availability(r.Context(), me(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"hours": h})
	return nil
}

func (s *Service) handleSetHours(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Hours []Hours `json:"hours"`
	}
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	h, err := s.SetAvailability(r.Context(), me(r), in.Hours)
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"hours": h})
	return nil
}

func (s *Service) handleAddBlock(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Start  time.Time `json:"start"`
		End    time.Time `json:"end"`
		Reason string    `json:"reason"`
	}
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	b, err := s.AddBlock(r.Context(), me(r), in.Start, in.End, in.Reason)
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusCreated, b)
	return nil
}

func (s *Service) handleRemoveBlock(w http.ResponseWriter, r *http.Request) error {
	if err := s.RemoveBlock(r.Context(), me(r), chi.URLParam(r, "id")); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

func (s *Service) handleSchedule(w http.ResponseWriter, r *http.Request) error {
	var day time.Time
	if v := r.URL.Query().Get("week"); v != "" {
		d, err := time.ParseInLocation("2006-01-02", v, wat)
		if err != nil {
			return e(http.StatusBadRequest, "bad_week", "Week must look like 2026-11-23.")
		}
		day = d
	}
	sch, err := s.WeekSchedule(r.Context(), me(r), day)
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, sch)
	return nil
}

func (s *Service) handleDoctorProfile(w http.ResponseWriter, r *http.Request) error {
	var in DoctorProfileUpdate
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	d, err := s.UpdateDoctorProfile(r.Context(), me(r), in)
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, d)
	return nil
}

// ---------- live consult ----------

func (s *Service) handleJoin(w http.ResponseWriter, r *http.Request) error {
	l, err := s.Join(r.Context(), me(r), chi.URLParam(r, "id"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, l)
	return nil
}

func (s *Service) handleAdmit(w http.ResponseWriter, r *http.Request) error {
	l, err := s.Admit(r.Context(), me(r), chi.URLParam(r, "id"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, l)
	return nil
}

func (s *Service) handleAskRecording(w http.ResponseWriter, r *http.Request) error {
	return s.replyConsult(w)(s.AskRecording(r.Context(), me(r), chi.URLParam(r, "id")))
}

func (s *Service) handleDecideRecording(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Allow *bool `json:"allow"`
	}
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	if in.Allow == nil {
		return e(400, "bad_body", "Say whether you allow recording.")
	}
	return s.replyConsult(w)(s.DecideRecording(r.Context(), me(r), chi.URLParam(r, "id"), *in.Allow))
}

func (s *Service) handleEnd(w http.ResponseWriter, r *http.Request) error {
	return s.replyConsult(w)(s.End(r.Context(), me(r), chi.URLParam(r, "id")))
}

func (s *Service) handleNoShow(w http.ResponseWriter, r *http.Request) error {
	return s.replyConsult(w)(s.NoShow(r.Context(), me(r), chi.URLParam(r, "id")))
}

func (s *Service) replyConsult(w http.ResponseWriter) func(*Consult, error) error {
	return func(c *Consult, err error) error {
		if err != nil {
			return err
		}
		httpx.JSON(w, http.StatusOK, c)
		return nil
	}
}

func (s *Service) handleToday(w http.ResponseWriter, r *http.Request) error {
	t, err := s.Today(r.Context(), me(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, t)
	return nil
}

func (s *Service) handleGiveConsent(w http.ResponseWriter, r *http.Request) error {
	var in ConsentInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	c, err := s.GiveConsent(r.Context(), me(r), in, peerIP(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusCreated, c)
	return nil
}

func (s *Service) handleCurrentConsent(w http.ResponseWriter, r *http.Request) error {
	c, err := s.CurrentConsent(r.Context(), me(r), r.URL.Query().Get("patient_id"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, c)
	return nil
}

func peerIP(r *http.Request) netip.Addr {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	a, _ := netip.ParseAddr(host)
	return a.Unmap()
}
