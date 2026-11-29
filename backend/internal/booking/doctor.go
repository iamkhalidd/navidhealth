package booking

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// Hours is one weekly window, as the doctor app sends it.
type Hours struct {
	Weekday  int    `json:"weekday"` // ISO: Monday = 1
	Starts   string `json:"starts"`  // HH:MM, WAT
	Ends     string `json:"ends"`
	SlotMins int    `json:"slot_mins"`
}

var slotSizes = []int{10, 15, 20, 30, 45, 60}

func parseClock(v string) (int, bool) {
	t, err := time.Parse("15:04", v)
	if err != nil {
		return 0, false
	}
	return t.Hour()*3600 + t.Minute()*60, true
}

func hhmm(sec int) string { return fmt.Sprintf("%02d:%02d", sec/3600, sec%3600/60) }

func checkHours(in []Hours) ([]rule, error) {
	if len(in) > 50 {
		return nil, errBadHours
	}
	out := make([]rule, 0, len(in))
	for _, h := range in {
		s, ok1 := parseClock(h.Starts)
		e, ok2 := parseClock(h.Ends)
		if !ok1 || !ok2 || h.Weekday < 1 || h.Weekday > 7 || e <= s || !slices.Contains(slotSizes, h.SlotMins) || e-s < h.SlotMins*60 {
			return nil, errBadHours
		}
		for _, o := range out {
			if o.Weekday == h.Weekday && s < o.Ends && o.Starts < e {
				return nil, errBadHours
			}
		}
		out = append(out, rule{Weekday: h.Weekday, Starts: s, Ends: e, SlotMins: h.SlotMins})
	}
	return out, nil
}

func toHours(rules []rule) []Hours {
	out := make([]Hours, len(rules))
	for i, r := range rules {
		out[i] = Hours{Weekday: r.Weekday, Starts: hhmm(r.Starts), Ends: hhmm(r.Ends), SlotMins: r.SlotMins}
	}
	return out
}

func (s *Service) Availability(ctx context.Context, doctorID string) ([]Hours, error) {
	rules, err := loadRules(ctx, s.db, doctorID)
	if err != nil {
		return nil, err
	}
	return toHours(rules), nil
}

// SetAvailability replaces the doctor's weekly hours. Booked consults stay as
// they are; only new bookings follow the new hours.
func (s *Service) SetAvailability(ctx context.Context, doctorID string, in []Hours) ([]Hours, error) {
	rules, err := checkHours(in)
	if err != nil {
		return nil, err
	}
	err = s.tx(ctx, func(tx pgx.Tx) error {
		// Lock the doctor row so a booking in flight sees old or new hours, not half.
		if _, err := tx.Exec(ctx, `SELECT 1 FROM doctors WHERE user_id = $1 FOR UPDATE`, doctorID); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `DELETE FROM availability_rules WHERE doctor_id = $1`, doctorID); err != nil {
			return err
		}
		for _, r := range rules {
			if _, err := tx.Exec(ctx, `
				INSERT INTO availability_rules (doctor_id, weekday, starts, ends, slot_mins)
				VALUES ($1, $2, $3::time, $4::time, $5)`,
				doctorID, r.Weekday, hhmm(r.Starts), hhmm(r.Ends), r.SlotMins); err != nil {
				return err
			}
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	return s.Availability(ctx, doctorID)
}

type Block struct {
	ID     string    `json:"id"`
	Start  time.Time `json:"start"`
	End    time.Time `json:"end"`
	Reason *string   `json:"reason"`
}

// AddBlock marks time off. It may not overlap another block; booked consults
// inside it stay booked (the doctor sees them and can sort them out).
func (s *Service) AddBlock(ctx context.Context, doctorID string, start, end time.Time, reason string) (*Block, error) {
	start, end = start.UTC(), end.UTC()
	if start.IsZero() || !end.After(start) || end.Sub(start) > 31*24*time.Hour {
		return nil, e(400, "bad_block", "Pick a start before the end, up to 31 days long.")
	}
	b := Block{Start: start, End: end}
	err := s.db.QueryRow(ctx, `
		INSERT INTO time_blocks (doctor_id, during, reason, created_at) VALUES ($1, tstzrange($2, $3, '[)'), NULLIF($4, ''), $5)
		RETURNING id, reason`, doctorID, start, end, clip(reason, 200), s.now()).Scan(&b.ID, &b.Reason)
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "23P01" {
		return nil, errBlockOverlap
	}
	if err != nil {
		return nil, err
	}
	return &b, nil
}

func (s *Service) RemoveBlock(ctx context.Context, doctorID, id string) error {
	if !uuidRE.MatchString(id) {
		return errBlockGone
	}
	tag, err := s.db.Exec(ctx, `DELETE FROM time_blocks WHERE id = $1 AND doctor_id = $2`, id, doctorID)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return errBlockGone
	}
	return nil
}

var errBlockGone = e(404, "not_found", "We couldn't find that blocked time.")

type Schedule struct {
	WeekStart time.Time  `json:"week_start"`
	Hours     []Hours    `json:"hours"`
	Consults  []*Consult `json:"consults"`
	Blocks    []Block    `json:"blocks"`
}

// WeekSchedule is the doctor's week (Monday 00:00 WAT onward) with consults
// that still matter and time blocks.
func (s *Service) WeekSchedule(ctx context.Context, doctorID string, day time.Time) (*Schedule, error) {
	if day.IsZero() {
		day = s.now()
	}
	d := day.In(wat)
	wd := int(d.Weekday())
	if wd == 0 {
		wd = 7
	}
	from := time.Date(d.Year(), d.Month(), d.Day()-(wd-1), 0, 0, 0, 0, wat)
	to := from.AddDate(0, 0, 7)
	now := s.now()

	hours, err := s.Availability(ctx, doctorID)
	if err != nil {
		return nil, err
	}
	sch := &Schedule{WeekStart: from.UTC(), Hours: hours, Consults: []*Consult{}, Blocks: []Block{}}

	rows, err := s.db.Query(ctx, consultSelect+`
		WHERE c.doctor_id = $1 AND c.during && tstzrange($2, $3)
		  AND c.status NOT IN ('expired', 'cancelled')
		  AND NOT (c.status = 'held' AND c.hold_expires_at <= $4)
		ORDER BY lower(c.during)`, doctorID, from, to, now)
	if err != nil {
		return nil, err
	}
	for rows.Next() {
		c, err := scanConsult(rows, now)
		if err != nil {
			rows.Close()
			return nil, err
		}
		sch.Consults = append(sch.Consults, c)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}

	rows, err = s.db.Query(ctx, `
		SELECT id, lower(during), upper(during), reason FROM time_blocks
		WHERE doctor_id = $1 AND during && tstzrange($2, $3) ORDER BY lower(during)`, doctorID, from, to)
	if err != nil {
		return nil, err
	}
	sch.Blocks, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (Block, error) {
		var b Block
		err := r.Scan(&b.ID, &b.Start, &b.End, &b.Reason)
		b.Start, b.End = b.Start.UTC(), b.End.UTC()
		return b, err
	})
	if err != nil {
		return nil, err
	}
	return sch, nil
}

// DoctorProfileUpdate changes what patients see. Nil fields stay as they are.
type DoctorProfileUpdate struct {
	Bio       *string   `json:"bio"`
	FeeKobo   *int64    `json:"fee_kobo"`
	Modes     *[]string `json:"modes"`
	Languages *[]string `json:"languages"`
	Online    *bool     `json:"available_now"`
}

var doctorLanguages = map[string]bool{"en": true, "pcm": true, "yo": true, "ha": true, "ig": true}

func (s *Service) UpdateDoctorProfile(ctx context.Context, doctorID string, u DoctorProfileUpdate) (*Doctor, error) {
	if u.Bio != nil {
		b := strings.TrimSpace(*u.Bio)
		if utf8.RuneCountInString(b) > 1000 {
			return nil, errBadProfile
		}
		u.Bio = &b
	}
	if u.FeeKobo != nil && (*u.FeeKobo < 0 || *u.FeeKobo > 10_000_000 || *u.FeeKobo%100 != 0) {
		return nil, errBadProfile
	}
	if u.FeeKobo != nil {
		if err := checkFeeRange(ctx, s.db, *u.FeeKobo); err != nil {
			return nil, err
		}
	}
	var modeList, langList []string
	if u.Modes != nil {
		if len(*u.Modes) == 0 {
			return nil, errBadProfile
		}
		for _, m := range *u.Modes {
			if !modes[m] {
				return nil, errBadProfile
			}
			if !slices.Contains(modeList, m) {
				modeList = append(modeList, m)
			}
		}
	}
	if u.Languages != nil {
		if len(*u.Languages) == 0 {
			return nil, errBadProfile
		}
		for _, l := range *u.Languages {
			if !doctorLanguages[l] {
				return nil, errBadProfile
			}
			if !slices.Contains(langList, l) {
				langList = append(langList, l)
			}
		}
	}
	tag, err := s.db.Exec(ctx, `
		UPDATE doctors SET
		  bio       = CASE WHEN $2::boolean THEN NULLIF($3, '') ELSE bio END,
		  fee_kobo  = coalesce($4, fee_kobo),
		  modes     = coalesce($5::text[]::consult_mode[], modes),
		  languages = coalesce($6::text[], languages),
		  online    = coalesce($7, online)
		WHERE user_id = $1`,
		doctorID, u.Bio != nil, deref(u.Bio), u.FeeKobo, modeList, langList, u.Online)
	if err != nil {
		return nil, err
	}
	if tag.RowsAffected() == 0 {
		return nil, errDoctorNotFound
	}
	// The profile is shown as patients see it; an unapproved doctor gets their own view.
	var d Doctor
	var fee int64
	var sum int
	err = s.db.QueryRow(ctx, `
		SELECT user_id, full_name, title, specialty, years, languages, modes::text[], fee_kobo,
		       rating_sum, rating_count, online, bio, credentials
		FROM doctors WHERE user_id = $1`, doctorID).
		Scan(&d.ID, &d.FullName, &d.Title, &d.Specialty, &d.Years, &d.Languages, &d.Modes, &fee,
			&sum, &d.RatingCount, &d.Online, &d.Bio, &d.Credentials)
	if err != nil {
		return nil, err
	}
	d.finish(fee, sum)
	return &d, nil
}

func deref(p *string) string {
	if p == nil {
		return ""
	}
	return *p
}
