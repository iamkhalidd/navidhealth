package admin

import (
	"context"
	"fmt"
	"net/netip"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/notify"
)

// Platform settings (super admins) and announcements (most roles).

// ---------- settings ----------

type Settings struct {
	BookingsPaused bool       `json:"bookings_paused"`
	PauseMessage   string     `json:"pause_message"`
	FeeMinKobo     int64      `json:"fee_min_kobo"`
	FeeMaxKobo     int64      `json:"fee_max_kobo"`
	FeeMin         string     `json:"fee_min"`
	FeeMax         string     `json:"fee_max"`
	UpdatedBy      string     `json:"updated_by,omitempty"`
	UpdatedAt      *time.Time `json:"updated_at,omitempty"`
}

type SettingsUpdate struct {
	BookingsPaused *bool   `json:"bookings_paused"`
	PauseMessage   *string `json:"pause_message"`
	FeeMinKobo     *int64  `json:"fee_min_kobo"`
	FeeMaxKobo     *int64  `json:"fee_max_kobo"`
}

const maxFeeKobo = 10_000_000

func (s *Service) Settings(ctx context.Context) (*Settings, error) {
	return readSettings(ctx, s.db, false)
}

func readSettings(ctx context.Context, q querier, lock bool) (*Settings, error) {
	sql := `
		SELECT p.bookings_paused, coalesce(p.pause_message, ''), p.fee_min_kobo, p.fee_max_kobo,
		       coalesce(nullif(u.display_name, ''), u.email::text, ''), p.updated_by IS NOT NULL, p.updated_at
		FROM platform_settings p LEFT JOIN users u ON u.id = p.updated_by
		WHERE p.id`
	if lock {
		sql += ` FOR UPDATE OF p`
	}
	var out Settings
	var touched bool
	var at time.Time
	if err := q.QueryRow(ctx, sql).Scan(&out.BookingsPaused, &out.PauseMessage, &out.FeeMinKobo, &out.FeeMaxKobo,
		&out.UpdatedBy, &touched, &at); err != nil {
		return nil, err
	}
	if touched {
		out.UpdatedAt = utc(&at)
	}
	out.FeeMin, out.FeeMax = naira(out.FeeMinKobo), naira(out.FeeMaxKobo)
	return &out, nil
}

func (s *Service) UpdateSettings(ctx context.Context, adminID string, in SettingsUpdate, ip netip.Addr) (*Settings, error) {
	var out *Settings
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var err error
		out, err = s.updateSettings(ctx, tx, adminID, in, ip)
		return err
	})
	return out, err
}

func (s *Service) updateSettings(ctx context.Context, tx querier, adminID string, in SettingsUpdate, ip netip.Addr) (*Settings, error) {
	cur, err := readSettings(ctx, tx, true)
	if err != nil {
		return nil, err
	}
	next := *cur
	if in.BookingsPaused != nil {
		next.BookingsPaused = *in.BookingsPaused
	}
	if in.PauseMessage != nil {
		next.PauseMessage = clean(*in.PauseMessage, 200)
	}
	if in.FeeMinKobo != nil {
		next.FeeMinKobo = *in.FeeMinKobo
	}
	if in.FeeMaxKobo != nil {
		next.FeeMaxKobo = *in.FeeMaxKobo
	}
	if next.BookingsPaused && next.PauseMessage == "" {
		return nil, bad("message_required", "Write the message patients see while bookings are paused.")
	}
	if next.FeeMinKobo < 0 || next.FeeMaxKobo > maxFeeKobo || next.FeeMinKobo > next.FeeMaxKobo ||
		next.FeeMinKobo%100 != 0 || next.FeeMaxKobo%100 != 0 {
		return nil, bad("bad_fee_range", "Fees go from ₦0 to ₦100,000 in whole naira, and the lowest can't be above the highest.")
	}

	var changes []string
	if next.BookingsPaused != cur.BookingsPaused {
		if next.BookingsPaused {
			changes = append(changes, "paused bookings")
		} else {
			changes = append(changes, "resumed bookings")
		}
	}
	if next.PauseMessage != cur.PauseMessage {
		changes = append(changes, "pause message")
	}
	if next.FeeMinKobo != cur.FeeMinKobo || next.FeeMaxKobo != cur.FeeMaxKobo {
		changes = append(changes, fmt.Sprintf("fees %s to %s", naira(next.FeeMinKobo), naira(next.FeeMaxKobo)))
	}
	if len(changes) == 0 {
		return cur, nil
	}
	var msg *string
	if next.PauseMessage != "" {
		msg = &next.PauseMessage
	}
	if _, err := tx.Exec(ctx, `
			UPDATE platform_settings
			SET bookings_paused = $1, pause_message = $2, fee_min_kobo = $3, fee_max_kobo = $4,
			    updated_by = $5, updated_at = $6
			WHERE id`, next.BookingsPaused, msg, next.FeeMinKobo, next.FeeMaxKobo, adminID, s.now()); err != nil {
		return nil, err
	}
	if err := logAccess(ctx, tx, adminID, "", "settings", "change", "platform_settings", "", ip, strings.Join(changes, ", ")); err != nil {
		return nil, err
	}
	return readSettings(ctx, tx, false)
}

// ---------- announcements ----------

type Announcement struct {
	ID        string    `json:"id"`
	Audience  string    `json:"audience"`
	Title     string    `json:"title"`
	Body      string    `json:"body"`
	SentBy    string    `json:"sent_by"`
	Reached   int       `json:"reached"`
	CreatedAt time.Time `json:"created_at"`
}

type AnnouncementList struct {
	Announcements []Announcement `json:"announcements"`
	// How many people each audience reaches right now.
	Patients int `json:"patients"`
	Doctors  int `json:"doctors"`
}

var audiences = map[string]bool{"patients": true, "doctors": true, "everyone": true}

// Active patient accounts, and approved doctors who can sign in.
const (
	patientAudience = `SELECT id FROM users WHERE role = 'patient' AND status = 'active'`
	doctorAudience  = `SELECT u.id FROM users u JOIN doctors d ON d.user_id = u.id
	                   WHERE u.role = 'doctor' AND u.status = 'active' AND d.status = 'approved'`
)

func (s *Service) Announcements(ctx context.Context) (*AnnouncementList, error) {
	out := AnnouncementList{Announcements: []Announcement{}}
	if err := s.db.QueryRow(ctx, `SELECT (SELECT count(*) FROM (`+patientAudience+`) p), (SELECT count(*) FROM (`+doctorAudience+`) d)`).
		Scan(&out.Patients, &out.Doctors); err != nil {
		return nil, err
	}
	rows, err := s.db.Query(ctx, `
		SELECT a.id, a.audience, a.title, a.body, coalesce(nullif(u.display_name, ''), u.email::text, 'Navid admin'),
		       a.reached, a.created_at
		FROM announcements a JOIN users u ON u.id = a.sent_by
		ORDER BY a.created_at DESC LIMIT 50`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var a Announcement
		if err := rows.Scan(&a.ID, &a.Audience, &a.Title, &a.Body, &a.SentBy, &a.Reached, &a.CreatedAt); err != nil {
			return nil, err
		}
		a.CreatedAt = a.CreatedAt.UTC()
		out.Announcements = append(out.Announcements, a)
	}
	return &out, rows.Err()
}

type AnnouncementInput struct {
	Audience string `json:"audience"`
	Title    string `json:"title"`
	Body     string `json:"body"`
}

// SendAnnouncement puts the message in each person's notifications and
// pushes it to those who haven't turned Navid news off.
func (s *Service) SendAnnouncement(ctx context.Context, adminID string, in AnnouncementInput, ip netip.Addr) (*Announcement, error) {
	var out *Announcement
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var err error
		out, err = s.sendAnnouncement(ctx, tx, adminID, in, ip)
		return err
	})
	return out, err
}

func (s *Service) sendAnnouncement(ctx context.Context, tx querier, adminID string, in AnnouncementInput, ip netip.Addr) (*Announcement, error) {
	if !audiences[in.Audience] {
		return nil, bad("bad_audience", "Send to patients, doctors or everyone.")
	}
	in.Title = strings.TrimSpace(in.Title)
	in.Body = strings.TrimSpace(in.Body)
	if n := utf8.RuneCountInString(in.Title); n < 3 || n > 80 {
		return nil, bad("bad_title", "Give it a title of 3 to 80 characters.")
	}
	if n := utf8.RuneCountInString(in.Body); n < 3 || n > 400 {
		return nil, bad("bad_body", "Write a message of 3 to 400 characters.")
	}
	var out Announcement
	if err := tx.QueryRow(ctx, `
			INSERT INTO announcements (audience, title, body, sent_by, created_at)
			VALUES ($1, $2, $3, $4, $5) RETURNING id`,
		in.Audience, in.Title, in.Body, adminID, s.now()).Scan(&out.ID); err != nil {
		return nil, err
	}
	type group struct{ sql, route string }
	var groups []group
	if in.Audience != "doctors" {
		groups = append(groups, group{patientAudience, "/notifications"})
	}
	if in.Audience != "patients" {
		groups = append(groups, group{doctorAudience, "/d"})
	}
	reached := 0
	for _, g := range groups {
		ids, err := collectIDs(ctx, tx, g.sql)
		if err != nil {
			return nil, err
		}
		for _, id := range ids {
			ok, err := notify.Add(ctx, tx, id, notify.Notice{
				Kind: notify.KindNews, Title: in.Title, Body: in.Body, Route: g.route,
				Data:      map[string]string{"announcement_id": out.ID},
				DedupeKey: "announce:" + out.ID, NoSMS: true,
			})
			if err != nil {
				return nil, err
			}
			if ok {
				reached++
			}
		}
	}
	if _, err := tx.Exec(ctx, `UPDATE announcements SET reached = $1 WHERE id = $2`, reached, out.ID); err != nil {
		return nil, err
	}
	if err := logAccess(ctx, tx, adminID, "", "announcement", "change", "announcement", out.ID, ip,
		fmt.Sprintf("sent to %s (%d people)", in.Audience, reached)); err != nil {
		return nil, err
	}
	name, err := adminName(ctx, tx, adminID)
	if err != nil {
		return nil, err
	}
	out.Audience, out.Title, out.Body, out.SentBy, out.Reached = in.Audience, in.Title, in.Body, name, reached
	out.CreatedAt = s.now().UTC()
	return &out, nil
}

func collectIDs(ctx context.Context, q querier, sql string) ([]string, error) {
	rows, err := q.Query(ctx, sql)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var ids []string
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}
