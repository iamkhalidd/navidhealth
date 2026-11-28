package messages

import (
	"context"
	"crypto/rand"
	"errors"
	"math/big"
	"net/netip"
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
	ip       = netip.MustParseAddr("10.0.0.2")
	now      = time.Date(2026, 11, 30, 9, 0, 0, 0, time.UTC)
)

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

func wantCode(t *testing.T, err error, code string) {
	t.Helper()
	var he *httpx.Error
	if !errors.As(err, &he) || he.Code != code {
		t.Fatalf("want error %q, got %v", code, err)
	}
}

type world struct{ doctor, user, patient, consult string }

func newWorld(t *testing.T, status string, start time.Time) world {
	t.Helper()
	var w world
	w.doctor = one[string](t, `INSERT INTO users (role, phone, password_hash) VALUES ('doctor', $1, 'test-only') RETURNING id`, "+23482"+digits(8))
	one[string](t, `INSERT INTO doctors (user_id, folio_number, full_name, specialty, fee_kobo, status, approved_at)
		VALUES ($1, $2, 'Ada Test', 'General practice', 1500000, 'approved', now()) RETURNING user_id`, w.doctor, "MDCN/T"+digits(8))
	w.user = one[string](t, `INSERT INTO users (role, phone) VALUES ('patient', $1) RETURNING id`, "+23481"+digits(8))
	w.patient = one[string](t, `INSERT INTO patients (user_id, navid_id, full_name) VALUES ($1, $2, 'Ayo Bello') RETURNING id`, w.user, "NV-T"+digits(8))
	w.consult = one[string](t, `INSERT INTO consults (patient_id, doctor_id, booked_by, mode, status, during, reason, price_kobo)
		VALUES ($1, $2, $3, 'video', $4, tstzrange($5, $6), 'Fever', 1500000) RETURNING id`,
		w.patient, w.doctor, w.user, status, start, start.Add(20*time.Minute))
	return w
}

func TestChat(t *testing.T) {
	s := setup(t)
	ctx := context.Background()
	w := newWorld(t, "completed", now.Add(-48*time.Hour))
	stranger := one[string](t, `INSERT INTO users (role, phone) VALUES ('patient', $1) RETURNING id`, "+23481"+digits(8))

	_, err := s.ForConsult(ctx, stranger, "patient", w.consult)
	wantCode(t, err, "consult_not_found")
	cp, err := s.ForConsult(ctx, w.user, "patient", w.consult)
	if err != nil || cp.With != "Dr. Ada Test" || !cp.CanSend {
		t.Fatalf("patient open: %+v %v", cp, err)
	}
	cd, err := s.ForConsult(ctx, w.doctor, "doctor", w.consult)
	if err != nil || cd.ID != cp.ID || cd.With != "Ayo Bello" {
		t.Fatalf("doctor open: %+v %v", cd, err)
	}
	_, err = s.Get(ctx, stranger, cp.ID)
	wantCode(t, err, "not_found")

	// Validation.
	_, _, err = s.Send(ctx, w.user, cp.ID, SendInput{Body: "hi"})
	wantCode(t, err, "bad_client_id")
	_, _, err = s.Send(ctx, w.user, cp.ID, SendInput{ClientID: "c0", Body: "   "})
	wantCode(t, err, "empty_message")
	_, _, err = s.Send(ctx, w.user, cp.ID, SendInput{ClientID: "c0", Body: strings.Repeat("a", 4001)})
	wantCode(t, err, "message_too_long")
	_, _, err = s.Send(ctx, stranger, cp.ID, SendInput{ClientID: "c0", Body: "hi"})
	wantCode(t, err, "not_found")

	// Send, retry, and the doctor gets one alert for two messages.
	m1, created, err := s.Send(ctx, w.user, cp.ID, SendInput{ClientID: "c1", Body: "My fever is back"})
	if err != nil || !created || !m1.Mine {
		t.Fatalf("send: %+v %v %v", m1, created, err)
	}
	again, created, err := s.Send(ctx, w.user, cp.ID, SendInput{ClientID: "c1", Body: "My fever is back"})
	if err != nil || created || again.ID != m1.ID {
		t.Fatalf("retry: %+v %v %v", again, created, err)
	}
	s.now = func() time.Time { return now.Add(time.Second) }
	if _, _, err := s.Send(ctx, w.user, cp.ID, SendInput{ClientID: "c2", Body: "And a headache"}); err != nil {
		t.Fatal(err)
	}
	alerts := one[int](t, `SELECT count(*) FROM notifications WHERE user_id = $1 AND kind = 'message'`, w.doctor)
	body := one[string](t, `SELECT body || title FROM notifications WHERE user_id = $1 AND kind = 'message'`, w.doctor)
	if alerts != 1 || strings.Contains(body, "fever") {
		t.Fatalf("doctor alerts %d %q", alerts, body)
	}

	list, err := s.List(ctx, w.doctor)
	if err != nil || len(list) != 1 || list[0].Unread != 2 || list[0].LastMessage.Body != "And a headache" || list[0].LastMessage.Mine {
		t.Fatalf("doctor list: %+v %v", list, err)
	}

	// Doctor reads: logged, unread cleared, alert cleared.
	p, err := s.Messages(ctx, w.doctor, "doctor", cp.ID, 1, "", ip)
	if err != nil || len(p.Messages) != 1 || p.Messages[0].Body != "And a headache" || p.NextCursor == "" || p.Messages[0].ClientID != "" {
		t.Fatalf("page: %+v %v", p, err)
	}
	p2, err := s.Messages(ctx, w.doctor, "doctor", cp.ID, 1, p.NextCursor, ip)
	if err != nil || len(p2.Messages) != 1 || p2.Messages[0].ID != m1.ID {
		t.Fatalf("page 2: %+v %v", p2, err)
	}
	if n := one[int](t, `SELECT count(*) FROM access_log WHERE actor_id = $1 AND record_type = 'messages'`, w.doctor); n != 1 {
		t.Fatalf("access rows %d", n)
	}
	s.now = func() time.Time { return now.Add(time.Minute) }
	if err := s.Read(ctx, w.doctor, cp.ID); err != nil {
		t.Fatal(err)
	}
	if c, _ := s.Get(ctx, w.doctor, cp.ID); c.Unread != 0 {
		t.Fatalf("unread after read %d", c.Unread)
	}
	if n := one[int](t, `SELECT count(*) FROM notifications WHERE user_id = $1 AND kind = 'message' AND read_at IS NULL`, w.doctor); n != 0 {
		t.Fatal("message alert not cleared")
	}

	// A week after the visit the patient can't write; the doctor still can.
	s.now = func() time.Time { return now.Add(8 * 24 * time.Hour) }
	_, _, err = s.Send(ctx, w.user, cp.ID, SendInput{ClientID: "c3", Body: "Still sick"})
	wantCode(t, err, "chat_closed")
	if _, _, err := s.Send(ctx, w.doctor, cp.ID, SendInput{ClientID: "d1", Body: "Please book a follow-up"}); err != nil {
		t.Fatal(err)
	}
	if c, _ := s.Get(ctx, w.user, cp.ID); c.CanSend || c.Unread != 1 {
		t.Fatalf("patient view after a week: %+v", c)
	}

	// The same client_id can't be replayed into another conversation.
	w2 := newWorld(t, "booked", now.Add(24*time.Hour))
	other, err := s.ForConsult(ctx, w2.user, "patient", w2.consult)
	if err != nil {
		t.Fatal(err)
	}
	_ = other
	one[string](t, `INSERT INTO conversation_members (conversation_id, user_id) VALUES ($1, $2) RETURNING user_id`, other.ID, w.user)
	_, _, err = s.Send(ctx, w.user, other.ID, SendInput{ClientID: "c1", Body: "x"})
	wantCode(t, err, "client_id_used")

	// Files must be the sender's own.
	f := one[string](t, `INSERT INTO files (patient_id, uploaded_by, kind, storage_key, mime, size_bytes, sha256)
		VALUES ($1, $2, 'photo', $3, 'image/jpeg', 10, 'x') RETURNING id`, w2.patient, w2.user, "k/"+digits(10))
	s.now = func() time.Time { return now }
	_, _, err = s.Send(ctx, w.user, cp.ID, SendInput{ClientID: "f1", FileID: &f})
	wantCode(t, err, "bad_file")
	if _, created, err := s.Send(ctx, w2.user, other.ID, SendInput{ClientID: "f1", FileID: &f}); err != nil || !created {
		t.Fatalf("file send %v %v", created, err)
	}
}
