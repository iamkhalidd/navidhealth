package notify

import (
	"context"
	"fmt"
	"log/slog"
	"net/http"
	"strconv"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/auth"
	"github.com/navid/backend/internal/platform/httpx"
)

// Routes mounts the inbox, alert choices and device registration. These work
// for every role: patients, doctors and pharmacists all get notifications.
func (s *Service) Routes(r chi.Router, requireAuth func(http.Handler) http.Handler) {
	r.Group(func(r chi.Router) {
		r.Use(requireAuth)
		r.Get("/notifications", httpx.Handle(s.handleList))
		r.Post("/notifications/read-all", httpx.Handle(s.handleReadAll))
		r.Post("/notifications/{id}/read", httpx.Handle(s.handleRead))
		r.Get("/me/notification-prefs", httpx.Handle(s.handlePrefs))
		r.Put("/me/notification-prefs", httpx.Handle(s.handleSetPrefs))
		r.Post("/me/devices", httpx.Handle(s.handleDevice))
		r.Post("/me/devices/remove", httpx.Handle(s.handleRemoveDevice))
	})
}

func me(r *http.Request) string { return auth.ClaimsFrom(r.Context()).UserID() }

func (s *Service) handleList(w http.ResponseWriter, r *http.Request) error {
	q := r.URL.Query()
	limit, _ := strconv.Atoi(q.Get("limit"))
	p, err := s.List(r.Context(), me(r), q.Get("unread") == "true", limit, q.Get("cursor"))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, p)
	return nil
}

func (s *Service) handleRead(w http.ResponseWriter, r *http.Request) error {
	if err := s.MarkRead(r.Context(), me(r), chi.URLParam(r, "id")); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

func (s *Service) handleReadAll(w http.ResponseWriter, r *http.Request) error {
	n, err := s.MarkAllRead(r.Context(), me(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]int64{"marked": n})
	return nil
}

func (s *Service) handlePrefs(w http.ResponseWriter, r *http.Request) error {
	p, err := s.Prefs(r.Context(), me(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"prefs": p})
	return nil
}

func (s *Service) handleSetPrefs(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Changes []PrefChange `json:"changes"`
	}
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	p, err := s.SetPrefs(r.Context(), me(r), in.Changes)
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"prefs": p})
	return nil
}

func (s *Service) handleDevice(w http.ResponseWriter, r *http.Request) error {
	var in DeviceInput
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	if err := s.RegisterDevice(r.Context(), me(r), in); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

func (s *Service) handleRemoveDevice(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Token string `json:"token"`
	}
	if err := httpx.Decode(r, &in); err != nil {
		return err
	}
	if err := s.RemoveDevice(r.Context(), me(r), in.Token); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

// ---------- visit reminders ----------

// RunReminders sends "your visit starts soon" at 30 and 10 minutes before.
func (s *Service) RunReminders(ctx context.Context, every time.Duration) {
	t := time.NewTicker(every)
	defer t.Stop()
	for {
		if _, err := s.RemindOnce(ctx); err != nil && ctx.Err() == nil {
			slog.Error("notify: reminders", "err", err)
		}
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		}
	}
}

// RemindOnce queues the reminders that are due. The dedupe key keeps each one
// to a single notification however often this runs.
func (s *Service) RemindOnce(ctx context.Context) (int, error) {
	now := s.now()
	type due struct {
		consultID, doctor, mode string
		start                   time.Time
		to                      []string
	}
	rows, err := s.db.Query(ctx, `
		SELECT c.id, d.title || ' ' || d.full_name, c.mode::text, lower(c.during),
		       array_remove(ARRAY[c.booked_by, p.user_id], NULL)
		FROM consults c JOIN doctors d ON d.user_id = c.doctor_id JOIN patients p ON p.id = c.patient_id
		WHERE c.status IN ('booked', 'waiting') AND lower(c.during) > $1 AND lower(c.during) <= $1 + interval '30 minutes'`, now)
	if err != nil {
		return 0, err
	}
	list, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (due, error) {
		var d due
		err := r.Scan(&d.consultID, &d.doctor, &d.mode, &d.start, &d.to)
		return d, err
	})
	if err != nil {
		return 0, err
	}
	made := 0
	for _, d := range list {
		mins, step := 30, "30"
		if d.start.Sub(now) <= 10*time.Minute {
			mins, step = 10, "10"
		}
		how := "Open the Navid app a few minutes early to check your camera and connection."
		if d.mode == "audio" {
			how = "Open the Navid app a few minutes early and find a quiet place."
		}
		err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
			// Patients and the booking account both get it; doctors see the queue.
			for _, u := range uniq(d.to) {
				ok, err := Add(ctx, tx, u, Notice{
					Kind:      KindConsult,
					Title:     fmt.Sprintf("Your visit starts in %d minutes", mins),
					Body:      fmt.Sprintf("With %s. %s", d.doctor, how),
					SMS:       fmt.Sprintf("Navid: your visit with %s starts in %d minutes. Open the Navid app to join.", d.doctor, mins),
					Route:     "/consult/" + d.consultID + "/waiting",
					Data:      map[string]string{"consult_id": d.consultID},
					DedupeKey: "consult:" + d.consultID + ":remind" + step,
					NoSMS:     step == "30", // one SMS per visit is enough
				})
				if err != nil {
					return err
				}
				if ok {
					made++
				}
			}
			return nil
		})
		if err != nil {
			return made, err
		}
	}
	return made, nil
}

func uniq(v []string) []string {
	seen := map[string]bool{}
	out := v[:0:0]
	for _, x := range v {
		if !seen[x] {
			seen[x] = true
			out = append(out, x)
		}
	}
	return out
}
