package records

import (
	"context"
	"errors"
	"log/slog"
	"regexp"
	"sort"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/notify"
)

const maxReminders = 30

var hhmm = regexp.MustCompile(`^([01][0-9]|2[0-3]):[0-5][0-9]$`)

type Reminder struct {
	ID        string    `json:"id"`
	PatientID string    `json:"patient_id"`
	Kind      string    `json:"kind"` // medicine, visit, test
	Title     string    `json:"title"`
	Times     []string  `json:"times"` // HH:MM, Lagos time
	Days      []int     `json:"days"`  // 1 = Monday ... 7 = Sunday
	ItemID    *string   `json:"item_id"`
	Active    bool      `json:"active"`
	CreatedAt time.Time `json:"created_at"`
}

type ReminderInput struct {
	PatientID string   `json:"patient_id"`
	Kind      string   `json:"kind"`
	Title     string   `json:"title"`
	Times     []string `json:"times"`
	Days      []int    `json:"days"`
	ItemID    *string  `json:"item_id"`
}

type ReminderPatch struct {
	Title  *string   `json:"title"`
	Times  *[]string `json:"times"`
	Days   *[]int    `json:"days"`
	Active *bool     `json:"active"`
}

const reminderSelect = `SELECT id, patient_id, kind, title,
	ARRAY(SELECT to_char(t, 'HH24:MI') FROM unnest(times) t ORDER BY t), days::int[], item_id, active, created_at FROM reminders`

func scanReminder(r pgx.CollectableRow) (Reminder, error) {
	var x Reminder
	err := r.Scan(&x.ID, &x.PatientID, &x.Kind, &x.Title, &x.Times, &x.Days, &x.ItemID, &x.Active, &x.CreatedAt)
	x.CreatedAt = x.CreatedAt.UTC()
	return x, err
}

func checkTimes(v []string) ([]string, error) {
	if len(v) == 0 || len(v) > 6 {
		return nil, bad("bad_times", "Set 1 to 6 times a day, like 08:00.")
	}
	seen := map[string]bool{}
	for _, t := range v {
		if !hhmm.MatchString(t) || seen[t] {
			return nil, bad("bad_times", "Use 24-hour times like 08:00 or 20:30, each once.")
		}
		seen[t] = true
	}
	out := append([]string(nil), v...)
	sort.Strings(out)
	return out, nil
}

func checkDays(v []int) ([]int, error) {
	if v == nil {
		return []int{1, 2, 3, 4, 5, 6, 7}, nil
	}
	if len(v) == 0 || len(v) > 7 {
		return nil, bad("bad_days", "Choose at least one day.")
	}
	seen := map[int]bool{}
	for _, d := range v {
		if d < 1 || d > 7 || seen[d] {
			return nil, bad("bad_days", "Days go from 1 (Monday) to 7 (Sunday), each once.")
		}
		seen[d] = true
	}
	out := append([]int(nil), v...)
	sort.Ints(out)
	return out, nil
}

func (s *Service) Reminders(ctx context.Context, userID, patientID string) ([]Reminder, error) {
	pid, err := patientFor(ctx, s.db, userID, patientID)
	if err != nil {
		return nil, err
	}
	rows, err := s.db.Query(ctx, reminderSelect+` WHERE patient_id = $1 ORDER BY created_at`, pid)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, scanReminder)
}

func (s *Service) AddReminder(ctx context.Context, userID string, in ReminderInput) (*Reminder, error) {
	if in.Kind != "medicine" && in.Kind != "visit" && in.Kind != "test" {
		return nil, bad("bad_kind", "Choose medicine, visit or test.")
	}
	title, ok := text(in.Title, 1, 80)
	if !ok {
		return nil, bad("bad_title", "Give the reminder a name (up to 80 characters).")
	}
	times, err := checkTimes(in.Times)
	if err != nil {
		return nil, err
	}
	days, err := checkDays(in.Days)
	if err != nil {
		return nil, err
	}
	var out Reminder
	err = s.tx(ctx, func(tx pgx.Tx) error {
		pid, err := patientFor(ctx, tx, userID, in.PatientID)
		if err != nil {
			return err
		}
		var n int
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM reminders WHERE patient_id = $1`, pid).Scan(&n); err != nil {
			return err
		}
		if n >= maxReminders {
			return bad("too_many", "You can have up to 30 reminders. Delete one you no longer need.")
		}
		if in.ItemID != nil {
			var ok bool
			if !uuidRE.MatchString(*in.ItemID) {
				return bad("bad_item", "That medicine isn't on this person's prescriptions.")
			}
			if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM prescription_items i JOIN prescriptions rx ON rx.id = i.prescription_id
				WHERE i.id = $1 AND rx.patient_id = $2)`, *in.ItemID, pid).Scan(&ok); err != nil {
				return err
			}
			if !ok {
				return bad("bad_item", "That medicine isn't on this person's prescriptions.")
			}
		}
		rows, err := tx.Query(ctx, `WITH r AS (
			INSERT INTO reminders (patient_id, kind, title, times, days, item_id, created_at)
			VALUES ($1, $2, $3, $4::time[], $5::smallint[], $6, $7) RETURNING *)
			SELECT id, patient_id, kind, title, ARRAY(SELECT to_char(t, 'HH24:MI') FROM unnest(times) t ORDER BY t),
			       days::int[], item_id, active, created_at FROM r`,
			pid, in.Kind, title, times, days, in.ItemID, s.now())
		if err != nil {
			return err
		}
		out, err = pgx.CollectExactlyOneRow(rows, scanReminder)
		return err
	})
	return &out, err
}

func (s *Service) UpdateReminder(ctx context.Context, userID, id string, p ReminderPatch) (*Reminder, error) {
	if !uuidRE.MatchString(id) {
		return nil, errNotFound
	}
	var title *string
	if p.Title != nil {
		t, ok := text(*p.Title, 1, 80)
		if !ok {
			return nil, bad("bad_title", "Give the reminder a name (up to 80 characters).")
		}
		title = &t
	}
	var times []string
	if p.Times != nil {
		var err error
		if times, err = checkTimes(*p.Times); err != nil {
			return nil, err
		}
	}
	var days []int
	if p.Days != nil {
		if *p.Days == nil {
			return nil, bad("bad_days", "Choose at least one day.")
		}
		var err error
		if days, err = checkDays(*p.Days); err != nil {
			return nil, err
		}
	}
	rows, err := s.db.Query(ctx, `WITH r AS (
		UPDATE reminders SET title = coalesce($3, title), times = coalesce($4::time[], times),
		       days = coalesce($5::smallint[], days), active = coalesce($6, active)
		WHERE id = $2 AND patient_id IN (`+mine+`) RETURNING *)
		SELECT id, patient_id, kind, title, ARRAY(SELECT to_char(t, 'HH24:MI') FROM unnest(times) t ORDER BY t),
		       days::int[], item_id, active, created_at FROM r`, userID, id, title, times, days, p.Active)
	if err != nil {
		return nil, err
	}
	out, err := pgx.CollectExactlyOneRow(rows, scanReminder)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, errNotFound
	}
	return &out, err
}

func (s *Service) DeleteReminder(ctx context.Context, userID, id string) error {
	if !uuidRE.MatchString(id) {
		return errNotFound
	}
	tag, err := s.db.Exec(ctx, `DELETE FROM reminders WHERE id = $2 AND patient_id IN (`+mine+`)`, userID, id)
	if err == nil && tag.RowsAffected() == 0 {
		return errNotFound
	}
	return err
}

// ---------- the reminder job ----------

// RunReminders sends due reminders every tick until ctx ends.
func (s *Service) RunReminders(ctx context.Context, every time.Duration) {
	t := time.NewTicker(every)
	defer t.Stop()
	for {
		if n, err := s.SendDueReminders(ctx); err != nil {
			slog.Error("reminders", "err", err)
		} else if n > 0 {
			slog.Info("reminders sent", "count", n)
		}
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		}
	}
}

// reminderWindow: a reminder is due when its time falls in the last few
// minutes. The dedupe key stops a second send when ticks overlap.
const reminderWindow = 3 * time.Minute

// SendDueReminders sends reminders whose time came up in the last few minutes
// (Lagos time). Medicine already ticked today is skipped.
func (s *Service) SendDueReminders(ctx context.Context) (int, error) {
	now := s.now().In(lagos)
	from := now.Add(-reminderWindow)
	midnight := from.Day() != now.Day() // the window starts today at 00:00, inclusive
	if midnight {
		from = time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, lagos)
	}
	weekday := int(now.Weekday())
	if weekday == 0 {
		weekday = 7
	}
	date := now.Format("2006-01-02")
	sent := 0
	err := s.tx(ctx, func(tx pgx.Tx) error {
		rows, err := tx.Query(ctx, `
			SELECT r.id, r.patient_id, r.kind, r.title, to_char(t, 'HH24:MI'), p.full_name, p.user_id
			FROM reminders r JOIN patients p ON p.id = r.patient_id, unnest(r.times) t
			WHERE r.active AND $1::smallint = ANY (r.days) AND (t > $2::time OR ($5 AND t = $2::time)) AND t <= $3::time
			  AND NOT (r.item_id IS NOT NULL AND EXISTS (
			      SELECT 1 FROM medication_doses d WHERE d.item_id = r.item_id AND d.taken_on = $4::date))`,
			weekday, from.Format("15:04:05"), now.Format("15:04:05"), date, midnight)
		if err != nil {
			return err
		}
		type due struct {
			id, patient, kind, title, at, name string
			user                               *string
		}
		list, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (due, error) {
			var d due
			return d, r.Scan(&d.id, &d.patient, &d.kind, &d.title, &d.at, &d.name, &d.user)
		})
		if err != nil {
			return err
		}
		for _, d := range list {
			users, err := careUsers(ctx, tx, d.patient)
			if err != nil {
				return err
			}
			for _, u := range users {
				heading := map[string]string{"medicine": "Time for your medicine", "visit": "Visit reminder", "test": "Lab test reminder"}[d.kind]
				if d.user == nil || *d.user != u { // a family member's reminder
					heading = map[string]string{"medicine": "Medicine time for ", "visit": "Visit reminder for ", "test": "Lab test reminder for "}[d.kind] + firstName(d.name)
				}
				ok, err := notify.Add(ctx, tx, u, notify.Notice{
					Kind: notify.KindReminder, Title: heading, Body: d.title + " · " + d.at,
					Route: "/reminders", Data: map[string]string{"reminder_id": d.id, "patient_id": d.patient},
					DedupeKey: "reminder:" + d.id + ":" + date + "T" + d.at,
				})
				if err != nil {
					return err
				}
				if ok {
					sent++
				}
			}
		}
		return nil
	})
	return sent, err
}
