// Package notify keeps the in-app notification list, each user's channel
// choices, device tokens for push, and the worker that sends push and SMS.
//
// Other packages call Add inside the transaction that made the change. The
// notification and its deliveries commit with it; the worker sends them after.
package notify

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/navid/backend/internal/platform/httpx"
	"github.com/navid/backend/internal/realtime"
)

// Alert kinds. The app groups its switches by these.
const (
	KindConsult  = "consult"  // reminders, booked, signed summary
	KindMessage  = "message"  // a doctor or patient wrote
	KindRx       = "rx"       // prescription signed or dispensed
	KindLab      = "lab"      // results ready
	KindPayment  = "payment"  // paid, refunded
	KindReminder = "reminder" // medicine, visit and test reminders the patient set
	KindAccount  = "account"  // data export ready, account deletion: push and SMS can't be turned off
	KindUrgent   = "urgent"   // escalations, critical results: push and SMS can't be turned off
	KindNews     = "news"     // announcements from Navid
)

// Channels.
const (
	Push     = "push"
	SMS      = "sms"
	WhatsApp = "whatsapp"
)

var channels = []string{Push, SMS, WhatsApp}

type kindInfo struct {
	label    string
	defaults map[string]bool
	locked   []string // channels that stay on
}

var kinds = map[string]kindInfo{
	KindConsult: {"Appointments and visit summaries", map[string]bool{Push: true, SMS: true}, nil},
	KindMessage: {"Messages", map[string]bool{Push: true}, nil},
	KindRx:      {"Prescriptions", map[string]bool{Push: true, SMS: true}, nil},
	KindLab:     {"Lab results", map[string]bool{Push: true, SMS: true}, nil},
	// Receipts already go by SMS from payments, so SMS is off by default here.
	KindPayment:  {"Payments and refunds", map[string]bool{Push: true}, nil},
	KindReminder: {"My reminders", map[string]bool{Push: true}, nil},
	KindAccount:  {"Account and security", map[string]bool{Push: true, SMS: true}, []string{Push, SMS}},
	KindUrgent:   {"Urgent clinical alerts", map[string]bool{Push: true, SMS: true}, []string{Push, SMS}},
	KindNews:     {"Navid news and updates", map[string]bool{Push: true}, nil},
}

var kindOrder = []string{KindConsult, KindMessage, KindRx, KindLab, KindPayment, KindReminder, KindAccount, KindUrgent, KindNews}

func locked(kind, channel string) bool {
	for _, c := range kinds[kind].locked {
		if c == channel {
			return true
		}
	}
	return false
}

// DB is what Add needs: a pgx.Tx (or the pool, in tests).
type DB interface {
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
}

// Notice is one notification. Title and Body show on the lock screen, so keep
// health details out of them: say what happened, not what was found.
type Notice struct {
	Kind      string
	Title     string
	Body      string
	Route     string            // where tapping goes in the app, e.g. /consult/<id>/summary
	Data      map[string]string // ids for the app
	SMS       string            // SMS text; empty uses the body
	DedupeKey string            // the same key for the same user makes no second notification
	NoSMS     bool              // push only, whatever the user chose (e.g. the early reminder)
}

// Add stores a notification for a user and queues its deliveries by the
// user's choices. It reports false if the dedupe key was already used.
func Add(ctx context.Context, q DB, userID string, n Notice) (bool, error) {
	if _, ok := kinds[n.Kind]; !ok {
		return false, errors.New("notify: unknown kind " + n.Kind)
	}
	if userID == "" {
		return false, nil
	}
	data, err := json.Marshal(orEmpty(n.Data))
	if err != nil {
		return false, err
	}
	var id string
	err = q.QueryRow(ctx, `
		INSERT INTO notifications (user_id, kind, title, body, route, data, dedupe_key)
		VALUES ($1, $2, $3, $4, $5, $6, $7)
		ON CONFLICT (user_id, dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING
		RETURNING id`, userID, n.Kind, clip(n.Title, 120), clip(n.Body, 500), n.Route, data, nullText(n.DedupeKey)).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	on, err := prefsFor(ctx, q, userID, n.Kind)
	if err != nil {
		return false, err
	}
	if n.NoSMS && !locked(n.Kind, SMS) {
		on[SMS], on[WhatsApp] = false, false
	}
	for _, ch := range channels {
		if !on[ch] {
			continue
		}
		if _, err := q.Exec(ctx, `INSERT INTO notification_deliveries (notification_id, channel) VALUES ($1, $2)`, id, ch); err != nil {
			return false, err
		}
	}
	if n.SMS != "" && on[SMS] {
		// Kept beside the notification so the worker can send it.
		if _, err := q.Exec(ctx, `UPDATE notifications SET data = data || jsonb_build_object('_sms', $2::text) WHERE id = $1`,
			id, clip(n.SMS, 300)); err != nil {
			return false, err
		}
	}
	return true, realtime.Publish(ctx, q, []string{userID}, realtime.NotificationNew,
		map[string]string{"notification_id": id, "kind": n.Kind})
}

func prefsFor(ctx context.Context, q DB, userID, kind string) (map[string]bool, error) {
	on := map[string]bool{}
	for ch, v := range kinds[kind].defaults {
		on[ch] = v
	}
	rows, err := q.Query(ctx, `SELECT channel::text, enabled FROM notification_prefs WHERE user_id = $1 AND kind = $2`, userID, kind)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var ch string
		var v bool
		if err := rows.Scan(&ch, &v); err != nil {
			return nil, err
		}
		on[ch] = v
	}
	for _, ch := range kinds[kind].locked {
		on[ch] = true
	}
	return on, rows.Err()
}

func orEmpty(m map[string]string) map[string]string {
	if m == nil {
		return map[string]string{}
	}
	return m
}

func nullText(v string) *string {
	if v == "" {
		return nil
	}
	return &v
}

func clip(v string, n int) string {
	v = strings.TrimSpace(v)
	if utf8.RuneCountInString(v) > n {
		v = string([]rune(v)[:n-1]) + "…"
	}
	return v
}

// ---------- the service behind the endpoints ----------

type Service struct {
	db  *pgxpool.Pool
	now func() time.Time
}

func New(db *pgxpool.Pool, now func() time.Time) *Service {
	if now == nil {
		now = time.Now
	}
	return &Service{db: db, now: now}
}

func e(status int, code, msg string) *httpx.Error { return httpx.NewError(status, code, msg) }

var (
	errNotFound   = e(http.StatusNotFound, "not_found", "We couldn't find that notification.")
	errBadPref    = e(http.StatusBadRequest, "bad_pref", "That alert type or channel isn't one we know.")
	errLocked     = e(http.StatusUnprocessableEntity, "urgent_locked", "Urgent and account alerts always come by push and SMS, so you don't miss them.")
	errBadDevice  = e(http.StatusBadRequest, "bad_device", "Send the push token and the platform (android, ios or web).")
	errBadCursor  = e(http.StatusBadRequest, "bad_cursor", "That page link has expired. Start from the top.")
	errTooMany    = e(http.StatusBadRequest, "too_many", "Too many changes at once.")
	maxDevices    = 10 // per user; the oldest go first
	maxTokenBytes = 4096
)

type Notification struct {
	ID        string            `json:"id"`
	Kind      string            `json:"kind"`
	Title     string            `json:"title"`
	Body      string            `json:"body"`
	Route     string            `json:"route"`
	Data      map[string]string `json:"data"`
	Read      bool              `json:"read"`
	CreatedAt time.Time         `json:"created_at"`
}

type Page struct {
	Items      []Notification `json:"notifications"`
	Unread     int            `json:"unread"`
	NextCursor string         `json:"next_cursor,omitempty"`
}

// List is the user's notifications, newest first.
func (s *Service) List(ctx context.Context, userID string, unreadOnly bool, limit int, cursor string) (*Page, error) {
	if limit <= 0 || limit > 50 {
		limit = 20
	}
	at, after, err := decodeCursor(cursor)
	if err != nil {
		return nil, err
	}
	rows, err := s.db.Query(ctx, `
		SELECT id, kind, title, body, route, data, read_at IS NOT NULL, created_at FROM notifications
		WHERE user_id = $1 AND (NOT $2 OR read_at IS NULL)
		  AND ($3::timestamptz IS NULL OR (created_at, id) < ($3, $4::uuid))
		ORDER BY created_at DESC, id DESC LIMIT $5`, userID, unreadOnly, at, after, limit+1)
	if err != nil {
		return nil, err
	}
	items, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (Notification, error) {
		var n Notification
		err := r.Scan(&n.ID, &n.Kind, &n.Title, &n.Body, &n.Route, &n.Data, &n.Read, &n.CreatedAt)
		delete(n.Data, "_sms")
		n.CreatedAt = n.CreatedAt.UTC()
		return n, err
	})
	if err != nil {
		return nil, err
	}
	p := &Page{Items: items}
	if len(items) > limit {
		p.Items = items[:limit]
		last := p.Items[limit-1]
		p.NextCursor = encodeCursor(last.CreatedAt, last.ID)
	}
	if p.Items == nil {
		p.Items = []Notification{}
	}
	err = s.db.QueryRow(ctx, `SELECT count(*) FROM notifications WHERE user_id = $1 AND read_at IS NULL`, userID).Scan(&p.Unread)
	return p, err
}

func (s *Service) MarkRead(ctx context.Context, userID, id string) error {
	if !uuidRE.MatchString(id) {
		return errNotFound
	}
	tag, err := s.db.Exec(ctx, `UPDATE notifications SET read_at = coalesce(read_at, $3) WHERE id = $1 AND user_id = $2`, id, userID, s.now())
	if err == nil && tag.RowsAffected() == 0 {
		return errNotFound
	}
	return err
}

func (s *Service) MarkAllRead(ctx context.Context, userID string) (int64, error) {
	tag, err := s.db.Exec(ctx, `UPDATE notifications SET read_at = $2 WHERE user_id = $1 AND read_at IS NULL`, userID, s.now())
	return tag.RowsAffected(), err
}

// ---------- preferences ----------

type Pref struct {
	Kind     string          `json:"kind"`
	Label    string          `json:"label"`
	Channels map[string]bool `json:"channels"`
	Locked   []string        `json:"locked"`               // channels that can't be turned off
	Why      string          `json:"why_locked,omitempty"` // shown under the disabled switch
}

type PrefChange struct {
	Kind    string `json:"kind"`
	Channel string `json:"channel"`
	Enabled bool   `json:"enabled"`
}

func (s *Service) Prefs(ctx context.Context, userID string) ([]Pref, error) {
	out := []Pref{}
	for _, k := range kindOrder {
		on, err := prefsFor(ctx, s.db, userID, k)
		if err != nil {
			return nil, err
		}
		p := Pref{Kind: k, Label: kinds[k].label, Channels: map[string]bool{}, Locked: []string{}}
		for _, ch := range channels {
			p.Channels[ch] = on[ch]
		}
		if l := kinds[k].locked; l != nil {
			p.Locked = l
			p.Why = "So you never miss advice to get care quickly."
		}
		out = append(out, p)
	}
	return out, nil
}

func (s *Service) SetPrefs(ctx context.Context, userID string, changes []PrefChange) ([]Pref, error) {
	if len(changes) > 30 {
		return nil, errTooMany
	}
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		for _, c := range changes {
			if _, ok := kinds[c.Kind]; !ok || !validChannel(c.Channel) {
				return errBadPref
			}
			if locked(c.Kind, c.Channel) && !c.Enabled {
				return errLocked
			}
			if _, err := tx.Exec(ctx, `
				INSERT INTO notification_prefs (user_id, kind, channel, enabled) VALUES ($1, $2, $3, $4)
				ON CONFLICT (user_id, kind, channel) DO UPDATE SET enabled = $4`, userID, c.Kind, c.Channel, c.Enabled); err != nil {
				return err
			}
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	return s.Prefs(ctx, userID)
}

func validChannel(c string) bool { return c == Push || c == SMS || c == WhatsApp }

// ---------- devices ----------

type DeviceInput struct {
	Token    string `json:"token"`
	Platform string `json:"platform"` // android, ios, web
}

// RegisterDevice stores an FCM token. A token that moves to another account
// (a shared phone) leaves the old one, so pushes don't go to the wrong person.
func (s *Service) RegisterDevice(ctx context.Context, userID string, in DeviceInput) error {
	in.Token = strings.TrimSpace(in.Token)
	if in.Token == "" || len(in.Token) > maxTokenBytes || (in.Platform != "android" && in.Platform != "ios" && in.Platform != "web") {
		return errBadDevice
	}
	return pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `
			INSERT INTO device_tokens (user_id, fcm_token, platform, last_seen_at) VALUES ($1, $2, $3, $4)
			ON CONFLICT (fcm_token) DO UPDATE SET user_id = $1, platform = $3, last_seen_at = $4`,
			userID, in.Token, in.Platform, s.now()); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `DELETE FROM device_tokens WHERE id IN (
			SELECT id FROM device_tokens WHERE user_id = $1 ORDER BY last_seen_at DESC OFFSET $2)`, userID, maxDevices)
		return err
	})
}

// RemoveDevice is for sign-out on that device.
func (s *Service) RemoveDevice(ctx context.Context, userID, token string) error {
	_, err := s.db.Exec(ctx, `DELETE FROM device_tokens WHERE user_id = $1 AND fcm_token = $2`, userID, strings.TrimSpace(token))
	return err
}
