package clinical

import (
	"net"
	"net/http"
	"net/netip"
	"time"

	"github.com/go-chi/chi/v5"

	"github.com/navid/backend/internal/auth"
	"github.com/navid/backend/internal/platform/httpx"
	"github.com/navid/backend/internal/platform/ratelimit"
)

// Routes mounts notes, prescribing, escalation, visit summaries and the
// pharmacy code check. requireAuth is the auth service's middleware.
func (s *Service) Routes(r chi.Router, requireAuth func(http.Handler) http.Handler) {
	r.Group(func(r chi.Router) {
		r.Use(requireAuth)

		patient := r.With(auth.RequireRole("patient"))
		patient.Get("/consults/{id}/summary", httpx.Handle(s.handleSummary))
		patient.Get("/health/prescriptions", httpx.Handle(s.handleMyPrescriptions))

		doctor := r.With(auth.RequireRole("doctor"))
		doctor.Post("/consults/{id}/escalate", httpx.Handle(s.handleEscalate))
		doctor.Get("/facilities", httpx.Handle(s.handleFacilities))

		// Booking already mounts /d, so these use full paths.
		doctor.Get("/d/drugs", httpx.Handle(s.handleDrugs))
		doctor.Get("/d/consults/{id}/note", httpx.Handle(s.handleGetNote))
		doctor.Put("/d/consults/{id}/note", httpx.Handle(s.handleSaveNote))
		doctor.Post("/d/consults/{id}/note/sign", httpx.Handle(s.handleSignNote))
		doctor.Get("/d/consults/{id}/note/history", httpx.Handle(s.handleNoteHistory))
		doctor.Post("/d/consults/{id}/rx/check", httpx.Handle(s.handleCheckRx))
		doctor.Post("/d/consults/{id}/prescriptions", httpx.Handle(s.handleSignRx))
		doctor.Get("/d/consults/{id}/prescriptions", httpx.Handle(s.handleConsultRx))

		// Codes are short, so guessing is throttled per address.
		r.Route("/pharmacy", func(r chi.Router) {
			r.Use(auth.RequireRole("pharmacist"))
			r.Use(ratelimit.New(30, time.Minute).Middleware)
			r.Get("/prescriptions/{code}", httpx.Handle(s.handleCheckCode))
			r.Post("/prescriptions/{code}/dispense", httpx.Handle(s.handleDispense))
		})
	})
}

func me(r *http.Request) string { return auth.ClaimsFrom(r.Context()).UserID() }

func peerIP(r *http.Request) netip.Addr {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	a, _ := netip.ParseAddr(host)
	return a.Unmap()
}

func id(r *http.Request) string { return chi.URLParam(r, "id") }

func reply[T any](w http.ResponseWriter, status int) func(T, error) error {
	return func(v T, err error) error {
		if err != nil {
			return err
		}
		httpx.JSON(w, status, v)
		return nil
	}
}

func (s *Service) handleGetNote(w http.ResponseWriter, r *http.Request) error {
	return reply[*Note](w, 200)(s.GetNote(r.Context(), me(r), id(r), peerIP(r)))
}

func (s *Service) handleSaveNote(w http.ResponseWriter, r *http.Request) error {
	var in NoteInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	return reply[*Note](w, 200)(s.SaveNote(r.Context(), me(r), id(r), in, peerIP(r)))
}

func (s *Service) handleSignNote(w http.ResponseWriter, r *http.Request) error {
	return reply[*Note](w, 200)(s.SignNote(r.Context(), me(r), id(r), peerIP(r)))
}

func (s *Service) handleNoteHistory(w http.ResponseWriter, r *http.Request) error {
	edits, err := s.NoteHistory(r.Context(), me(r), id(r))
	return reply[map[string]any](w, 200)(map[string]any{"edits": edits}, err)
}

func (s *Service) handleDrugs(w http.ResponseWriter, r *http.Request) error {
	drugs, err := s.SearchDrugs(r.Context(), r.URL.Query().Get("q"))
	return reply[map[string]any](w, 200)(map[string]any{"drugs": drugs}, err)
}

type rxBody struct {
	Items []RxItem `json:"items"`
}

func (s *Service) handleCheckRx(w http.ResponseWriter, r *http.Request) error {
	var in rxBody
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	return reply[*Check](w, 200)(s.CheckPrescription(r.Context(), me(r), id(r), in.Items))
}

func (s *Service) handleSignRx(w http.ResponseWriter, r *http.Request) error {
	var in rxBody
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	return reply[*Prescription](w, 201)(s.SignPrescription(r.Context(), me(r), id(r), in.Items, peerIP(r)))
}

func (s *Service) handleConsultRx(w http.ResponseWriter, r *http.Request) error {
	list, err := s.ConsultPrescriptions(r.Context(), me(r), id(r))
	return reply[map[string]any](w, 200)(map[string]any{"prescriptions": list}, err)
}

func (s *Service) handleMyPrescriptions(w http.ResponseWriter, r *http.Request) error {
	list, err := s.MyPrescriptions(r.Context(), me(r), r.URL.Query().Get("patient_id"))
	return reply[map[string]any](w, 200)(map[string]any{"prescriptions": list}, err)
}

func (s *Service) handleSummary(w http.ResponseWriter, r *http.Request) error {
	return reply[*Summary](w, 200)(s.VisitSummary(r.Context(), me(r), id(r)))
}

func (s *Service) handleEscalate(w http.ResponseWriter, r *http.Request) error {
	var in EscalateInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	return reply[*Escalation](w, 201)(s.Escalate(r.Context(), me(r), id(r), in, peerIP(r)))
}

func (s *Service) handleFacilities(w http.ResponseWriter, r *http.Request) error {
	list, err := s.Facilities(r.Context(), r.URL.Query().Get("area"))
	return reply[map[string]any](w, 200)(map[string]any{"facilities": list}, err)
}

func (s *Service) handleCheckCode(w http.ResponseWriter, r *http.Request) error {
	return reply[*PharmacyView](w, 200)(s.CheckCode(r.Context(), me(r), chi.URLParam(r, "code"), peerIP(r)))
}

func (s *Service) handleDispense(w http.ResponseWriter, r *http.Request) error {
	return reply[*PharmacyView](w, 200)(s.Dispense(r.Context(), me(r), chi.URLParam(r, "code"), peerIP(r)))
}
