package booking

import (
	"context"
	"sort"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// querier is satisfied by both the pool and a transaction.
type querier interface {
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
}

type rule struct {
	Weekday  int // ISO: Monday = 1
	Starts   int // seconds after midnight, WAT
	Ends     int
	SlotMins int
}

type span struct{ Start, End time.Time }

func (a span) overlaps(b span) bool { return a.Start.Before(b.End) && b.Start.Before(a.End) }

// generate lists every slot the weekly rules give between from and to.
func generate(rules []rule, from, to time.Time) []span {
	var out []span
	f := from.In(wat)
	for d := time.Date(f.Year(), f.Month(), f.Day(), 0, 0, 0, 0, wat); d.Before(to); d = d.AddDate(0, 0, 1) {
		wd := int(d.Weekday())
		if wd == 0 {
			wd = 7
		}
		for _, r := range rules {
			if r.Weekday != wd || r.SlotMins <= 0 {
				continue
			}
			step := r.SlotMins * 60
			for t := r.Starts; t+step <= r.Ends; t += step {
				s := span{d.Add(time.Duration(t) * time.Second), d.Add(time.Duration(t+step) * time.Second)}
				if !s.Start.Before(from) && !s.End.After(to) {
					out = append(out, s)
				}
			}
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Start.Before(out[j].Start) })
	// Overlapping rules could give the same slot twice.
	dedup := out[:0]
	for i, s := range out {
		if i == 0 || !s.Start.Equal(out[i-1].Start) {
			dedup = append(dedup, s)
		}
	}
	return dedup
}

// subtract drops slots that overlap a busy span or start before earliest.
func subtract(slots, busy []span, earliest time.Time) []span {
	var out []span
	for _, s := range slots {
		if s.Start.Before(earliest) {
			continue
		}
		free := true
		for _, b := range busy {
			if s.overlaps(b) {
				free = false
				break
			}
		}
		if free {
			out = append(out, s)
		}
	}
	return out
}

func loadRules(ctx context.Context, q querier, doctorID string) ([]rule, error) {
	rows, err := q.Query(ctx, `
		SELECT weekday, extract(epoch FROM starts)::int, extract(epoch FROM ends)::int, slot_mins
		FROM availability_rules WHERE doctor_id = $1 ORDER BY weekday, starts`, doctorID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (rule, error) {
		var x rule
		err := r.Scan(&x.Weekday, &x.Starts, &x.Ends, &x.SlotMins)
		return x, err
	})
}

// loadBusy returns blocked time and live bookings for a doctor in a range.
func loadBusy(ctx context.Context, q querier, doctorID string, from, to, now time.Time) ([]span, error) {
	rows, err := q.Query(ctx, `
		SELECT lower(during), upper(during) FROM time_blocks
		WHERE doctor_id = $1 AND during && tstzrange($2, $3)
		UNION ALL
		SELECT lower(c.during), upper(c.during) FROM consults c
		WHERE c.doctor_id = $1 AND c.during && tstzrange($2, $3) AND `+live("$4"),
		doctorID, from, to, now)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (span, error) {
		var s span
		err := r.Scan(&s.Start, &s.End)
		return s, err
	})
}

// live is the SQL test for a consult that still takes up its slot. Holds past
// their expiry don't count, even before the sweeper marks them.
func live(nowParam string) string {
	return `(c.status IN ('booked', 'waiting', 'in_progress') OR (c.status = 'held' AND c.hold_expires_at > ` + nowParam + `))`
}

// Slot is one bookable time.
type Slot struct {
	Start time.Time `json:"start"`
	End   time.Time `json:"end"`
}

// Slots lists a doctor's free times between from and to.
func (s *Service) Slots(ctx context.Context, doctorID string, from, to time.Time, mode string) ([]Slot, error) {
	now := s.now()
	if from.IsZero() {
		from = now
	}
	if to.IsZero() {
		to = from.Add(7 * 24 * time.Hour)
	}
	if !to.After(from) || to.Sub(from) > maxSlotRange {
		return nil, errBadRange
	}
	if to.After(now.Add(bookAhead)) {
		to = now.Add(bookAhead)
	}
	d, err := s.doctorBasics(ctx, s.db, doctorID, false)
	if err != nil {
		return nil, err
	}
	if mode != "" && !d.offers(mode) {
		return nil, errBadMode
	}
	rules, err := loadRules(ctx, s.db, doctorID)
	if err != nil {
		return nil, err
	}
	busy, err := loadBusy(ctx, s.db, doctorID, from, to, now)
	if err != nil {
		return nil, err
	}
	free := subtract(generate(rules, from, to), busy, now.Add(bookingLead))
	out := make([]Slot, len(free))
	for i, f := range free {
		out[i] = Slot{Start: f.Start.UTC(), End: f.End.UTC()}
	}
	return out, nil
}
