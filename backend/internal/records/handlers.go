package records

import (
	"context"
	"encoding/json"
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

// Routes mounts health records, labs, reminders, family and settings.
func (s *Service) Routes(r chi.Router, requireAuth func(http.Handler) http.Handler) {
	r.Group(func(r chi.Router) {
		r.Use(requireAuth)

		r.Get("/me/settings", httpx.Handle(s.handleSettings))
		r.Put("/me/settings", httpx.Handle(s.handleSetSettings))

		p := r.With(auth.RequireRole("patient"))
		p.Get("/health", httpx.Handle(s.handleChart))
		p.Get("/health/vitals", httpx.Handle(s.handleVitals))
		p.Post("/health/vitals", httpx.Handle(s.handleAddVital))
		p.Post("/health/allergies", httpx.Handle(s.handleAddAllergy))
		p.Delete("/health/allergies/{id}", httpx.Handle(s.handleRemoveAllergy))
		p.Post("/health/conditions", httpx.Handle(s.handleAddCondition))
		p.Delete("/health/conditions/{id}", httpx.Handle(s.handleRemoveCondition))
		p.Get("/health/today-meds", httpx.Handle(s.handleTodayMeds))
		p.Put("/health/today-meds/{id}", httpx.Handle(s.handleTaken(true)))
		p.Delete("/health/today-meds/{id}", httpx.Handle(s.handleTaken(false)))
		p.Get("/health/labs", httpx.Handle(s.handleLabs))

		p.Get("/reminders", httpx.Handle(s.handleReminders))
		p.Post("/reminders", httpx.Handle(s.handleAddReminder))
		p.Patch("/reminders/{id}", httpx.Handle(s.handleUpdateReminder))
		p.Delete("/reminders/{id}", httpx.Handle(s.handleDeleteReminder))

		p.Get("/me/family", httpx.Handle(s.handleFamily))
		p.With(ratelimit.New(10, time.Hour).Middleware).Post("/me/family", httpx.Handle(s.handleAddMember))
		p.Patch("/me/family/{id}", httpx.Handle(s.handleUpdateChild))
		p.Delete("/me/family/{id}", httpx.Handle(s.handleRemoveMember))
		p.Post("/me/family/invites/{id}/accept", httpx.Handle(s.handleInvite(s.AcceptInvite)))
		p.Post("/me/family/invites/{id}/decline", httpx.Handle(s.handleInvite(s.DeclineInvite)))
		p.Post("/me/family/invites/{id}/cancel", httpx.Handle(s.handleInvite(s.CancelInvite)))
		p.Post("/me/carers/{id}/revoke", httpx.Handle(s.handleInvite(s.RevokeCarer)))

		// Booking already mounts /d, so these use full paths.
		d := r.With(auth.RequireRole("doctor"))
		d.Get("/d/patients/{id}", httpx.Handle(s.handleDoctorChart))
		d.Post("/d/patients/{id}/allergies", httpx.Handle(s.handleDoctorAllergy))
		d.Post("/d/patients/{id}/conditions", httpx.Handle(s.handleDoctorCondition))
		d.Get("/d/lab-tests", httpx.Handle(s.handleLabTests))
		d.Get("/d/labs", httpx.Handle(s.handleLabList))
		d.Post("/d/consults/{id}/lab-orders", httpx.Handle(s.handleOrderLab))
		d.Get("/d/lab-results", httpx.Handle(s.handleDoctorResults))
		d.Post("/d/lab-results/{id}/sign", httpx.Handle(s.handleSignResult))

		// Codes are short, so guessing is throttled per address.
		r.Route("/lab", func(r chi.Router) {
			r.Use(auth.RequireRole("lab"))
			r.Use(ratelimit.New(30, time.Minute).Middleware)
			r.Get("/orders/{code}", httpx.Handle(s.handleLabLookup))
			r.Post("/orders/{code}/results", httpx.Handle(s.handleSubmitResult))
		})
	})
}

func userOf(r *http.Request) string { return auth.ClaimsFrom(r.Context()).UserID() }

func id(r *http.Request) string { return chi.URLParam(r, "id") }

func patientQ(r *http.Request) string { return r.URL.Query().Get("patient_id") }

func peerIP(r *http.Request) netip.Addr {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	a, _ := netip.ParseAddr(host)
	return a.Unmap()
}

// reply writes v with status, or returns the error.
func reply[T any](w http.ResponseWriter, status int) func(T, error) error {
	return func(v T, err error) error {
		if err != nil {
			return err
		}
		httpx.JSON(w, status, v)
		return nil
	}
}

func list[T any](w http.ResponseWriter, key string) func([]T, error) error {
	return func(v []T, err error) error {
		if err != nil {
			return err
		}
		if v == nil {
			v = []T{}
		}
		httpx.JSON(w, http.StatusOK, map[string]any{key: v})
		return nil
	}
}

func noContent(w http.ResponseWriter, err error) error {
	if err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

func (s *Service) handleChart(w http.ResponseWriter, r *http.Request) error {
	return reply[*Chart](w, 200)(s.Chart(r.Context(), userOf(r), patientQ(r)))
}

func (s *Service) handleVitals(w http.ResponseWriter, r *http.Request) error {
	limit, _ := strconv.Atoi(r.URL.Query().Get("limit"))
	return list[Vital](w, "vitals")(s.Vitals(r.Context(), userOf(r), patientQ(r), r.URL.Query().Get("kind"), limit))
}

func (s *Service) handleAddVital(w http.ResponseWriter, r *http.Request) error {
	var in VitalInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	return reply[*Vital](w, 201)(s.AddVital(r.Context(), userOf(r), in))
}

func (s *Service) handleAddAllergy(w http.ResponseWriter, r *http.Request) error {
	var in AllergyInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	return reply[*Allergy](w, 201)(s.AddAllergy(r.Context(), userOf(r), in))
}

func (s *Service) handleRemoveAllergy(w http.ResponseWriter, r *http.Request) error {
	return noContent(w, s.RemoveAllergy(r.Context(), userOf(r), id(r)))
}

func (s *Service) handleAddCondition(w http.ResponseWriter, r *http.Request) error {
	var in ConditionInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	return reply[*Condition](w, 201)(s.AddCondition(r.Context(), userOf(r), in))
}

func (s *Service) handleRemoveCondition(w http.ResponseWriter, r *http.Request) error {
	return noContent(w, s.RemoveCondition(r.Context(), userOf(r), id(r)))
}

func (s *Service) handleTodayMeds(w http.ResponseWriter, r *http.Request) error {
	return list[TodayMed](w, "medicines")(s.TodayMeds(r.Context(), userOf(r), patientQ(r)))
}

func (s *Service) handleTaken(taken bool) func(http.ResponseWriter, *http.Request) error {
	return func(w http.ResponseWriter, r *http.Request) error {
		return reply[*TodayMed](w, 200)(s.SetTaken(r.Context(), userOf(r), id(r), taken))
	}
}

func (s *Service) handleLabs(w http.ResponseWriter, r *http.Request) error {
	return list[LabOrder](w, "lab_orders")(s.PatientLabs(r.Context(), userOf(r), patientQ(r)))
}

func (s *Service) handleReminders(w http.ResponseWriter, r *http.Request) error {
	return list[Reminder](w, "reminders")(s.Reminders(r.Context(), userOf(r), patientQ(r)))
}

func (s *Service) handleAddReminder(w http.ResponseWriter, r *http.Request) error {
	var in ReminderInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	return reply[*Reminder](w, 201)(s.AddReminder(r.Context(), userOf(r), in))
}

func (s *Service) handleUpdateReminder(w http.ResponseWriter, r *http.Request) error {
	var in ReminderPatch
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	return reply[*Reminder](w, 200)(s.UpdateReminder(r.Context(), userOf(r), id(r), in))
}

func (s *Service) handleDeleteReminder(w http.ResponseWriter, r *http.Request) error {
	return noContent(w, s.DeleteReminder(r.Context(), userOf(r), id(r)))
}

func (s *Service) handleFamily(w http.ResponseWriter, r *http.Request) error {
	return reply[*Family](w, 200)(s.Family(r.Context(), userOf(r)))
}

func (s *Service) handleAddMember(w http.ResponseWriter, r *http.Request) error {
	var in MemberInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	return reply[*AddResult](w, 201)(s.AddMember(r.Context(), userOf(r), in))
}

func (s *Service) handleUpdateChild(w http.ResponseWriter, r *http.Request) error {
	var in ChildPatch
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	return reply[*Member](w, 200)(s.UpdateChild(r.Context(), userOf(r), id(r), in))
}

func (s *Service) handleRemoveMember(w http.ResponseWriter, r *http.Request) error {
	return noContent(w, s.RemoveMember(r.Context(), userOf(r), id(r)))
}

// handleInvite runs a yes/no family action on the {id} in the path.
func (s *Service) handleInvite(fn func(ctx context.Context, userID, id string) error) func(http.ResponseWriter, *http.Request) error {
	return func(w http.ResponseWriter, r *http.Request) error {
		return noContent(w, fn(r.Context(), userOf(r), id(r)))
	}
}

func (s *Service) handleSettings(w http.ResponseWriter, r *http.Request) error {
	return reply[map[string]json.RawMessage](w, 200)(s.Settings(r.Context(), userOf(r)))
}

func (s *Service) handleSetSettings(w http.ResponseWriter, r *http.Request) error {
	var in map[string]json.RawMessage
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	return reply[map[string]json.RawMessage](w, 200)(s.SetSettings(r.Context(), userOf(r), in))
}

// ---------- doctor ----------

func (s *Service) handleDoctorChart(w http.ResponseWriter, r *http.Request) error {
	return reply[*Chart](w, 200)(s.DoctorChart(r.Context(), userOf(r), id(r), peerIP(r)))
}

func (s *Service) handleDoctorAllergy(w http.ResponseWriter, r *http.Request) error {
	var in AllergyInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	in.PatientID = id(r)
	return reply[*Allergy](w, 201)(s.DoctorAddAllergy(r.Context(), userOf(r), in, peerIP(r)))
}

func (s *Service) handleDoctorCondition(w http.ResponseWriter, r *http.Request) error {
	var in ConditionInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	in.PatientID = id(r)
	return reply[*Condition](w, 201)(s.DoctorAddCondition(r.Context(), userOf(r), in, peerIP(r)))
}

func (s *Service) handleLabTests(w http.ResponseWriter, r *http.Request) error {
	return list[LabTest](w, "tests")(s.LabTests(r.Context()))
}

func (s *Service) handleLabList(w http.ResponseWriter, r *http.Request) error {
	return list[Lab](w, "labs")(s.Labs(r.Context()))
}

func (s *Service) handleOrderLab(w http.ResponseWriter, r *http.Request) error {
	var in OrderInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	return reply[*LabOrder](w, 201)(s.OrderLab(r.Context(), userOf(r), id(r), in, peerIP(r)))
}

func (s *Service) handleDoctorResults(w http.ResponseWriter, r *http.Request) error {
	return list[LabOrder](w, "results")(s.DoctorResults(r.Context(), userOf(r), r.URL.Query().Get("status")))
}

func (s *Service) handleSignResult(w http.ResponseWriter, r *http.Request) error {
	var in SignInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	return reply[*LabOrder](w, 200)(s.SignResult(r.Context(), userOf(r), id(r), in, peerIP(r)))
}

// ---------- lab partner ----------

func (s *Service) handleLabLookup(w http.ResponseWriter, r *http.Request) error {
	return reply[*LabView](w, 200)(s.LabLookup(r.Context(), userOf(r), chi.URLParam(r, "code"), peerIP(r)))
}

func (s *Service) handleSubmitResult(w http.ResponseWriter, r *http.Request) error {
	var in ResultInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	return reply[*LabView](w, 201)(s.SubmitResult(r.Context(), userOf(r), chi.URLParam(r, "code"), in, peerIP(r)))
}
