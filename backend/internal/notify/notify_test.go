package notify

import (
	"context"
	"crypto/rand"
	"errors"
	"math/big"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/navid/backend/internal/platform/database"
	"github.com/navid/backend/internal/platform/httpx"
)

var (
	poolOnce sync.Once
	pool     *pgxpool.Pool
	poolErr  error
)

var now = time.Date(2026, 11, 30, 9, 0, 0, 0, time.UTC)

func setup(t *testing.T) *Service {
	t.Helper()
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		t.Skip("TEST_DATABASE_URL not set")
	}
	poolOnce.Do(func() {
		pool, poolErr = database.Open(context.Background(), url, 10)
		if poolErr == nil {
			_, poolErr = database.Migrate(pool)
		}
	})
	if poolErr != nil {
		t.Fatal(poolErr)
	}
	return New(pool, func() time.Time { return now })
}

func digits(n int) string {
	var s string
	for range n {
		d, _ := rand.Int(rand.Reader, big.NewInt(10))
		s += d.String()
	}
	return s
}

func one[T any](t *testing.T, sql string, args ...any) T {
	t.Helper()
	var v T
	if err := pool.QueryRow(context.Background(), sql, args...).Scan(&v); err != nil {
		t.Fatal(err)
	}
	return v
}

func newUser(t *testing.T) string {
	return one[string](t, `INSERT INTO users (role, phone) VALUES ('patient', $1) RETURNING id`, "+23481"+digits(8))
}

func wantCode(t *testing.T, err error, code string) {
	t.Helper()
	var he *httpx.Error
	if !errors.As(err, &he) || he.Code != code {
		t.Fatalf("want error %q, got %v", code, err)
	}
}

func channelsOf(t *testing.T, notificationTitle, user string) string {
	return one[string](t, `SELECT coalesce(string_agg(d.channel::text, ',' ORDER BY d.channel), '') FROM notifications n
		LEFT JOIN notification_deliveries d ON d.notification_id = n.id WHERE n.user_id = $1 AND n.title = $2`, user, notificationTitle)
}

func TestAddAndPrefs(t *testing.T) {
	s := setup(t)
	ctx := context.Background()
	u := newUser(t)

	ok, err := Add(ctx, pool, u, Notice{Kind: KindConsult, Title: "A", Body: "b", Route: "/x", DedupeKey: "k1", SMS: "Navid: hi"})
	if err != nil || !ok {
		t.Fatalf("add: %v %v", ok, err)
	}
	if ok, _ := Add(ctx, pool, u, Notice{Kind: KindConsult, Title: "A", Body: "b", Route: "/x", DedupeKey: "k1"}); ok {
		t.Fatal("dedupe key made a second notification")
	}
	if got := channelsOf(t, "A", u); got != "push,sms" {
		t.Fatalf("channels %q", got)
	}
	if _, err := Add(ctx, pool, u, Notice{Kind: "nope", Title: "x"}); err == nil {
		t.Fatal("unknown kind accepted")
	}

	// Turn SMS off for visits, WhatsApp on.
	_, err = s.SetPrefs(ctx, u, []PrefChange{{KindConsult, SMS, false}, {KindConsult, WhatsApp, true}})
	if err != nil {
		t.Fatal(err)
	}
	_, _ = Add(ctx, pool, u, Notice{Kind: KindConsult, Title: "B", Body: "b", Route: "/x"})
	if got := channelsOf(t, "B", u); got != "push,whatsapp" {
		t.Fatalf("channels after prefs %q", got)
	}
	_, _ = Add(ctx, pool, u, Notice{Kind: KindConsult, Title: "C", Body: "b", Route: "/x", NoSMS: true})
	if got := channelsOf(t, "C", u); got != "push" {
		t.Fatalf("NoSMS channels %q", got)
	}

	// Urgent can't be turned off, and stays on even if a row says otherwise.
	_, err = s.SetPrefs(ctx, u, []PrefChange{{KindUrgent, SMS, false}})
	wantCode(t, err, "urgent_locked")
	_, err = s.SetPrefs(ctx, u, []PrefChange{{"bogus", SMS, true}})
	wantCode(t, err, "bad_pref")
	_, _ = pool.Exec(ctx, `INSERT INTO notification_prefs (user_id, kind, channel, enabled) VALUES ($1, 'urgent', 'push', false)`, u)
	_, _ = Add(ctx, pool, u, Notice{Kind: KindUrgent, Title: "U", Body: "b", Route: "/x", NoSMS: true})
	if got := channelsOf(t, "U", u); got != "push,sms" {
		t.Fatalf("urgent channels %q", got)
	}

	prefs, err := s.Prefs(ctx, u)
	if err != nil || len(prefs) != 8 || prefs[0].Channels[SMS] || !prefs[0].Channels[WhatsApp] || len(prefs[6].Locked) != 2 || len(prefs[7].Locked) != 2 {
		t.Fatalf("prefs: %+v %v", prefs, err)
	}
}

func TestInbox(t *testing.T) {
	s := setup(t)
	ctx := context.Background()
	u, other := newUser(t), newUser(t)
	for i := range 5 {
		_, _ = Add(ctx, pool, u, Notice{Kind: KindMessage, Title: "M" + string(rune('0'+i)), Body: "b", Route: "/m", SMS: "secret"})
	}
	p, err := s.List(ctx, u, false, 3, "")
	if err != nil || len(p.Items) != 3 || p.Unread != 5 || p.NextCursor == "" {
		t.Fatalf("page 1: %+v %v", p, err)
	}
	if _, ok := p.Items[0].Data["_sms"]; ok {
		t.Fatal("SMS text leaked into the list")
	}
	p2, err := s.List(ctx, u, false, 3, p.NextCursor)
	if err != nil || len(p2.Items) != 2 || p2.NextCursor != "" || p2.Items[0].ID == p.Items[2].ID {
		t.Fatalf("page 2: %+v %v", p2, err)
	}
	_, err = s.List(ctx, u, false, 3, "garbage!")
	wantCode(t, err, "bad_cursor")

	if err := s.MarkRead(ctx, other, p.Items[0].ID); err == nil {
		t.Fatal("someone else marked my notification read")
	}
	if err := s.MarkRead(ctx, u, p.Items[0].ID); err != nil {
		t.Fatal(err)
	}
	if p, _ := s.List(ctx, u, true, 10, ""); p.Unread != 4 || len(p.Items) != 4 {
		t.Fatalf("unread %+v", p)
	}
	if n, err := s.MarkAllRead(ctx, u); err != nil || n != 4 {
		t.Fatalf("read all %d %v", n, err)
	}
}

type fakeSMS struct{ sent []string }

func (f *fakeSMS) Send(_ context.Context, phone, text string) error {
	f.sent = append(f.sent, phone+": "+text)
	return nil
}

type fakePush struct {
	sent []string
	bad  map[string]bool
	fail bool
}

func (f *fakePush) Push(_ context.Context, token string, m PushMessage) error {
	if f.bad[token] {
		return ErrBadToken
	}
	if f.fail {
		return errors.New("fcm down")
	}
	f.sent = append(f.sent, token+": "+m.Title+" "+m.Data["kind"])
	return nil
}

func status(t *testing.T, user, channel string) (string, int) {
	t.Helper()
	var st string
	var n int
	if err := pool.QueryRow(context.Background(), `SELECT d.status, d.attempts FROM notification_deliveries d JOIN notifications n ON n.id = d.notification_id
		WHERE n.user_id = $1 AND d.channel = $2 ORDER BY d.id DESC LIMIT 1`, user, channel).Scan(&st, &n); err != nil {
		t.Fatal(err)
	}
	return st, n
}

func TestWorker(t *testing.T) {
	s := setup(t)
	ctx := context.Background()
	clock := now
	sms, push := &fakeSMS{}, &fakePush{bad: map[string]bool{}}
	w := NewWorker(pool, sms, push, func() time.Time { return clock })
	drain := func() {
		for {
			n, err := w.RunOnce(ctx)
			if err != nil {
				t.Fatal(err)
			}
			if n == 0 {
				return
			}
		}
	}

	// No devices: push is skipped, SMS sent with its own text.
	u := newUser(t)
	_, _ = Add(ctx, pool, u, Notice{Kind: KindRx, Title: "Rx", Body: "b", Route: "/r", SMS: "Navid: your code"})
	drain()
	if st, _ := status(t, u, Push); st != "skipped" {
		t.Fatalf("push with no devices: %s", st)
	}
	if st, _ := status(t, u, SMS); st != "sent" || !anyHas(sms.sent, "Navid: your code") {
		t.Fatalf("sms: %s %v", st, sms.sent)
	}

	// Two devices, one stale: sent to the good one, stale one dropped.
	if err := s.RegisterDevice(ctx, u, DeviceInput{Token: "good-" + digits(6), Platform: "android"}); err != nil {
		t.Fatal(err)
	}
	stale := "stale-" + digits(6)
	_ = s.RegisterDevice(ctx, u, DeviceInput{Token: stale, Platform: "ios"})
	push.bad[stale] = true
	wantCode(t, s.RegisterDevice(ctx, u, DeviceInput{Token: "x", Platform: "symbian"}), "bad_device")
	_, _ = Add(ctx, pool, u, Notice{Kind: KindMessage, Title: "Msg", Body: "b", Route: "/m"})
	drain()
	if st, _ := status(t, u, Push); st != "sent" || !anyHas(push.sent, "Msg message") {
		t.Fatalf("push: %s %v", st, push.sent)
	}
	if n := one[int](t, `SELECT count(*) FROM device_tokens WHERE user_id = $1`, u); n != 1 {
		t.Fatalf("devices left %d", n)
	}

	// FCM down: retried with backoff, then failed after 5 tries.
	push.fail = true
	_, _ = Add(ctx, pool, u, Notice{Kind: KindMessage, Title: "Retry", Body: "b", Route: "/m"})
	for i := 1; i <= maxAttempts; i++ {
		drain()
		st, n := status(t, u, Push)
		if n != i || (i < maxAttempts && st != "pending") || (i == maxAttempts && st != "failed") {
			t.Fatalf("attempt %d: %s %d", i, st, n)
		}
		clock = clock.Add(time.Hour)
	}

	// A token moving to another account leaves the first one.
	v := newUser(t)
	tok := one[string](t, `SELECT fcm_token FROM device_tokens WHERE user_id = $1`, u)
	_ = s.RegisterDevice(ctx, v, DeviceInput{Token: tok, Platform: "android"})
	if n := one[int](t, `SELECT count(*) FROM device_tokens WHERE user_id = $1`, u); n != 0 {
		t.Fatalf("token still on first account")
	}
	_ = s.RemoveDevice(ctx, v, tok)
	if n := one[int](t, `SELECT count(*) FROM device_tokens WHERE fcm_token = $1`, tok); n != 0 {
		t.Fatal("remove device")
	}
}

func TestReminders(t *testing.T) {
	s := setup(t)
	ctx := context.Background()
	doc := one[string](t, `INSERT INTO users (role, phone, password_hash) VALUES ('doctor', $1, 'test-only') RETURNING id`, "+23482"+digits(8))
	one[string](t, `INSERT INTO doctors (user_id, folio_number, full_name, specialty, fee_kobo, status, approved_at)
		VALUES ($1, $2, 'Ada Test', 'General practice', 1500000, 'approved', now()) RETURNING user_id`, doc, "MDCN/T"+digits(8))
	u := newUser(t)
	pt := one[string](t, `INSERT INTO patients (user_id, navid_id, full_name) VALUES ($1, $2, 'Ayo Bello') RETURNING id`, u, "NV-T"+digits(8))
	start := now.Add(25 * time.Minute)
	c := one[string](t, `INSERT INTO consults (patient_id, doctor_id, booked_by, mode, status, during, reason, price_kobo)
		VALUES ($1, $2, $3, 'video', 'booked', tstzrange($4, $5), 'Fever', 1500000) RETURNING id`, pt, doc, u, start, start.Add(20*time.Minute))

	if _, err := s.RemindOnce(ctx); err != nil {
		t.Fatal(err)
	}
	_, _ = s.RemindOnce(ctx) // no repeat
	key := "consult:" + c + ":remind30"
	if n := one[int](t, `SELECT count(*) FROM notifications WHERE user_id = $1 AND dedupe_key = $2`, u, key); n != 1 {
		t.Fatalf("30-minute reminders %d", n)
	}
	if got := channelsOf(t, "Your visit starts in 30 minutes", u); got != "push" {
		t.Fatalf("30-minute channels %q", got)
	}
	s.now = func() time.Time { return start.Add(-8 * time.Minute) }
	_, _ = s.RemindOnce(ctx)
	if got := channelsOf(t, "Your visit starts in 10 minutes", u); got != "push,sms" {
		t.Fatalf("10-minute channels %q", got)
	}
}

func anyHas(list []string, sub string) bool {
	for _, v := range list {
		if strings.Contains(v, sub) {
			return true
		}
	}
	return false
}
