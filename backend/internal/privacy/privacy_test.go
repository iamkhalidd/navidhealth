package privacy

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"math/big"
	"net/http"
	"net/netip"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/navid/backend/internal/auth"
	"github.com/navid/backend/internal/platform/database"
	"github.com/navid/backend/internal/platform/httpx"
	"github.com/navid/backend/internal/platform/storage"
)

var (
	poolOnce sync.Once
	pool     *pgxpool.Pool
	poolErr  error
	ip       = netip.MustParseAddr("10.0.0.3")
)

type clock struct {
	mu sync.Mutex
	t  time.Time
}

func (c *clock) now() time.Time      { c.mu.Lock(); defer c.mu.Unlock(); return c.t }
func (c *clock) add(d time.Duration) { c.mu.Lock(); c.t = c.t.Add(d); c.mu.Unlock() }

// fakeCodes accepts 246810 and counts the codes sent.
type fakeCodes struct{ sent int }

func (f *fakeCodes) SendDeleteCode(context.Context, string) (*auth.CodeSent, error) {
	f.sent++
	return &auth.CodeSent{}, nil
}

func (f *fakeCodes) CheckDeleteCode(_ context.Context, _, code string) error {
	if code != "246810" {
		return httpx.NewError(http.StatusBadRequest, "wrong_code", "That code isn't right.")
	}
	return nil
}

func setup(t *testing.T) (*Service, *clock, *fakeCodes, storage.Store) {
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
	store, err := storage.NewLocal(t.TempDir(), bytes.Repeat([]byte{7}, 32))
	if err != nil {
		t.Fatal(err)
	}
	c := &clock{t: time.Now().UTC().Truncate(time.Second)}
	codes := &fakeCodes{}
	return New(pool, store, codes, c.now), c, codes, store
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

func exec(t *testing.T, sql string, args ...any) {
	t.Helper()
	if _, err := pool.Exec(context.Background(), sql, args...); err != nil {
		t.Fatal(err)
	}
}

func wantCode(t *testing.T, err error, code string) {
	t.Helper()
	var he *httpx.Error
	if !errors.As(err, &he) || he.Code != code {
		t.Fatalf("want error %q, got %v", code, err)
	}
}

type world struct{ doctor, user, patient, navid, child, consult string }

// newWorld makes a doctor, a patient with a child, and a finished visit with
// a signed note, a reading, an allergy, a consent, a message and a chart view.
func newWorld(t *testing.T, now time.Time) world {
	t.Helper()
	var w world
	w.doctor = one[string](t, `INSERT INTO users (role, phone, password_hash) VALUES ('doctor', $1, 'test-only') RETURNING id`, "+23482"+digits(8))
	exec(t, `INSERT INTO doctors (user_id, folio_number, full_name, specialty, fee_kobo, status, approved_at)
		VALUES ($1, $2, 'Ada Test', 'General practice', 1500000, 'approved', now())`, w.doctor, "MDCN/T"+digits(8))
	w.user = one[string](t, `INSERT INTO users (role, phone) VALUES ('patient', $1) RETURNING id`, "+23481"+digits(8))
	w.navid = "NV-T" + digits(8)
	w.patient = one[string](t, `INSERT INTO patients (user_id, navid_id, full_name, sex, date_of_birth) VALUES ($1, $2, 'Adaọbi Bello', 'female', '1990-04-02') RETURNING id`, w.user, w.navid)
	w.child = one[string](t, `INSERT INTO patients (navid_id, full_name) VALUES ($1, 'Tobi Bello') RETURNING id`, "NV-T"+digits(8))
	exec(t, `INSERT INTO patient_guardians (patient_id, guardian_id, relation, consent_method) VALUES ($1, $2, 'Child', 'guardian')`, w.child, w.patient)

	start := now.Add(-48 * time.Hour)
	w.consult = one[string](t, `INSERT INTO consults (patient_id, doctor_id, booked_by, mode, status, during, reason, price_kobo)
		VALUES ($1, $2, $3, 'video', 'completed', tstzrange($4, $5), 'Fever & cough', 1500000) RETURNING id`,
		w.patient, w.doctor, w.user, start, start.Add(20*time.Minute))
	exec(t, `INSERT INTO consult_notes (consult_id, subjective, assessment, plan, icd10_codes, advice, signed_by, signed_at)
		VALUES ($1, 'Fever for 3 days', 'Likely malaria', 'Test, then treat', '{B54}', '{"Drink water","Rest"}', $2, $3)`,
		w.consult, w.doctor, start.Add(30*time.Minute))
	exec(t, `INSERT INTO allergies (patient_id, substance, reaction, recorded_by) VALUES ($1, 'Penicillin', 'Rash', $2)`, w.patient, w.doctor)
	exec(t, `INSERT INTO vitals (patient_id, kind, value, value2, unit, measured_at) VALUES ($1, 'bp', 128, 82, 'mmHg', $2)`, w.patient, start)
	exec(t, `INSERT INTO consents (patient_id, given_by, version, record_consults, ai_notes, share_with_gp) VALUES ($1, $2, 'v1', true, false, true)`, w.patient, w.user)
	cv := one[string](t, `INSERT INTO conversations (patient_id, doctor_id) VALUES ($1, $2) RETURNING id`, w.patient, w.doctor)
	exec(t, `INSERT INTO messages (conversation_id, sender_id, client_id, body) VALUES ($1, $2, $3, 'Take the test today <please>')`, cv, w.doctor, "c"+digits(8))
	exec(t, `INSERT INTO access_log (actor_id, actor_role, patient_id, area, action, record_type, record_id) VALUES ($1, 'doctor', $2, 'chart', 'view', 'chart', $2)`, w.doctor, w.patient)
	return w
}

func TestAccessLogAndExports(t *testing.T) {
	s, c, _, store := setup(t)
	ctx := context.Background()
	w := newWorld(t, c.now())
	stranger := one[string](t, `INSERT INTO users (role, phone) VALUES ('patient', $1) RETURNING id`, "+23481"+digits(8))
	one[string](t, `INSERT INTO patients (user_id, navid_id, full_name) VALUES ($1, $2, 'Stranger') RETURNING id`, stranger, "NV-T"+digits(8))

	// Access log: the patient sees the doctor; a stranger can't see it.
	page, err := s.AccessLog(ctx, w.user, "", "")
	if err != nil || len(page.Entries) != 1 || page.Next != "" {
		t.Fatalf("access log: %+v %v", page, err)
	}
	if en := page.Entries[0]; en.Who != "Dr. Ada Test" || en.Detail != "General practice" || en.What != "Opened your health record" || en.You {
		t.Fatalf("entry: %+v", en)
	}
	_, err = s.AccessLog(ctx, stranger, w.patient, "")
	wantCode(t, err, "patient_not_found")
	_, err = s.AccessLog(ctx, w.user, "", "abc")
	wantCode(t, err, "bad_cursor")
	if cp, err := s.AccessLog(ctx, w.user, w.child, ""); err != nil || len(cp.Entries) != 0 {
		t.Fatalf("child log: %+v %v", cp, err)
	}
	audit, err := s.DoctorAudit(ctx, w.doctor, "")
	if err != nil || len(audit.Items) == 0 || audit.Items[0].NavidID != w.navid || audit.Items[0].What != "Opened the health record" {
		t.Fatalf("audit: %+v %v", audit, err)
	}

	// Request: format checked, one at a time.
	_, err = s.RequestExport(ctx, w.user, "docx", "")
	wantCode(t, err, "bad_format")
	_, err = s.RequestExport(ctx, stranger, "pdf", w.patient)
	wantCode(t, err, "patient_not_found")
	x1, err := s.RequestExport(ctx, w.user, "pdf", "")
	if err != nil || x1.Status != "queued" || x1.PatientID != w.patient || x1.SizeBytes != nil {
		t.Fatalf("request: %+v %v", x1, err)
	}
	_, err = s.RequestExport(ctx, w.user, "fhir", "")
	wantCode(t, err, "export_in_progress")
	_, err = s.Download(ctx, w.user, x1.ID, ip)
	wantCode(t, err, "export_not_ready")

	// The job makes it; the patient is told.
	if n, err := s.MakeExports(ctx); err != nil || n < 1 {
		t.Fatalf("make: %d %v", n, err)
	}
	list, err := s.Exports(ctx, w.user)
	if err != nil || len(list) != 1 || list[0].Status != "ready" || list[0].SizeBytes == nil || list[0].ExpiresAt == nil {
		t.Fatalf("list: %+v %v", list, err)
	}
	if n := one[int](t, `SELECT count(*) FROM notifications WHERE user_id = $1 AND kind = 'account'`, w.user); n != 1 {
		t.Fatalf("ready notices: %d", n)
	}
	_, err = s.Download(ctx, stranger, x1.ID, ip)
	wantCode(t, err, "not_found")
	f, err := s.Download(ctx, w.user, x1.ID, ip)
	if err != nil || !bytes.HasPrefix(f.Data, []byte("%PDF-1.4")) || f.Mime != "application/pdf" || f.Name != "navid-record-"+w.navid+".pdf" {
		t.Fatalf("download: %v %+v", err, f)
	}
	for _, want := range []string{"Adaobi Bello", "Penicillin", "Likely malaria", "128/82 mmHg", "Dr. Ada Test", "Opened your health record"} {
		if !bytes.Contains(f.Data, []byte(want)) {
			t.Fatalf("PDF is missing %q", want)
		}
	}
	page, _ = s.AccessLog(ctx, w.user, "", "")
	if len(page.Entries) != 2 || !page.Entries[0].You || page.Entries[0].Action != "export" || page.Entries[0].Who != "You" {
		t.Fatalf("download not logged: %+v", page.Entries)
	}

	// FHIR for the same person, and one for the child.
	x2, err := s.RequestExport(ctx, w.user, "fhir", "")
	if err != nil {
		t.Fatal(err)
	}
	x3, err := s.RequestExport(ctx, w.user, "pdf", w.child)
	if err != nil {
		t.Fatal(err)
	}
	_, err = s.RequestExport(ctx, w.user, "pdf", w.child)
	wantCode(t, err, "export_in_progress")
	if n, err := s.MakeExports(ctx); err != nil || n != 2 {
		t.Fatalf("make 2: %d %v", n, err)
	}
	_, err = s.RequestExport(ctx, w.user, "pdf", "")
	wantCode(t, err, "too_many_exports")

	f, err = s.Download(ctx, w.user, x2.ID, ip)
	if err != nil || f.Mime != "application/fhir+json" {
		t.Fatalf("fhir download: %v", err)
	}
	var bundle struct {
		ResourceType string `json:"resourceType"`
		Entry        []struct {
			FullURL  string         `json:"fullUrl"`
			Resource map[string]any `json:"resource"`
		} `json:"entry"`
	}
	if err := json.Unmarshal(f.Data, &bundle); err != nil || bundle.ResourceType != "Bundle" {
		t.Fatalf("bundle: %v", err)
	}
	types := map[string]int{}
	seen := map[string]bool{}
	for _, en := range bundle.Entry {
		types[en.Resource["resourceType"].(string)]++
		if seen[en.FullURL] || !strings.HasPrefix(en.FullURL, "urn:uuid:") {
			t.Fatalf("bad or repeated fullUrl %q", en.FullURL)
		}
		seen[en.FullURL] = true
	}
	for _, want := range []string{"Patient", "AllergyIntolerance", "Observation", "Encounter", "Composition", "Communication"} {
		if types[want] != 1 {
			t.Fatalf("bundle has %d %s: %v", types[want], want, types)
		}
	}
	if !bytes.Contains(f.Data, []byte(`"85354-9"`)) || !bytes.Contains(f.Data, []byte(`"B54"`)) || bytes.Contains(f.Data, []byte(w.user)) {
		t.Fatal("bundle codes wrong, or it leaks the user id")
	}
	if f, err = s.Download(ctx, w.user, x3.ID, ip); err != nil || bytes.Contains(f.Data, []byte("Penicillin")) || !bytes.Contains(f.Data, []byte("Tobi Bello")) {
		t.Fatalf("child copy: %v", err)
	}

	// After 7 days the copies are gone, file and all.
	key := one[string](t, `SELECT f.storage_key FROM data_exports x JOIN files f ON f.id = x.file_id WHERE x.id = $1`, x1.ID)
	c.add(exportKeep + time.Minute)
	_, err = s.Download(ctx, w.user, x1.ID, ip)
	wantCode(t, err, "export_expired")
	if n, err := s.ExpireExports(ctx); err != nil || n < 3 {
		t.Fatalf("expire: %d %v", n, err)
	}
	if _, err := store.Get(ctx, key); !errors.Is(err, storage.ErrNotFound) {
		t.Fatalf("file still stored: %v", err)
	}
	if list, _ := s.Exports(ctx, w.user); list[0].Status != "expired" || list[0].SizeBytes != nil {
		t.Fatalf("after expiry: %+v", list[0])
	}
}

func TestExportRetries(t *testing.T) {
	s, c, _, _ := setup(t)
	ctx := context.Background()
	w := newWorld(t, c.now())
	x, err := s.RequestExport(ctx, w.user, "pdf", "")
	if err != nil {
		t.Fatal(err)
	}
	// A run that died mid-way is picked up again after a while, then given up.
	exec(t, `UPDATE data_exports SET status = 'running', attempts = 3, started_at = $2 WHERE id = $1`, x.ID, c.now().Add(-time.Hour))
	if _, err := s.MakeExports(ctx); err != nil {
		t.Fatal(err)
	}
	if st := one[string](t, `SELECT status::text FROM data_exports WHERE id = $1`, x.ID); st != "failed" {
		t.Fatalf("status %s", st)
	}
	if n := one[int](t, `SELECT count(*) FROM notifications WHERE user_id = $1 AND title LIKE 'We couldn''t%'`, w.user); n != 1 {
		t.Fatalf("failure notices: %d", n)
	}
	if _, err := s.RequestExport(ctx, w.user, "pdf", ""); err != nil {
		t.Fatalf("new request after failure: %v", err)
	}
}

func TestDeletion(t *testing.T) {
	s, c, codes, store := setup(t)
	ctx := context.Background()
	w := newWorld(t, c.now())
	here := one[string](t, `INSERT INTO sessions (user_id, refresh_token_hash, expires_at) VALUES ($1, $2, $3) RETURNING id`, w.user, "h"+digits(12), c.now().Add(time.Hour))
	other := one[string](t, `INSERT INTO sessions (user_id, refresh_token_hash, expires_at) VALUES ($1, $2, $3) RETURNING id`, w.user, "h"+digits(12), c.now().Add(time.Hour))
	exec(t, `INSERT INTO reminders (patient_id, kind, title, times) VALUES ($1, 'medicine', 'Malaria tabs', '{08:00}')`, w.patient)

	// A visit coming up (for the child) blocks it.
	start := c.now().Add(24 * time.Hour)
	visit := one[string](t, `INSERT INTO consults (patient_id, doctor_id, booked_by, mode, status, during, reason, price_kobo)
		VALUES ($1, $2, $3, 'video', 'booked', tstzrange($4, $5), 'Cough', 1500000) RETURNING id`,
		w.child, w.doctor, w.user, start, start.Add(20*time.Minute))
	d, err := s.DeletionStatus(ctx, w.user)
	if err != nil || d.Status != "active" || len(d.Visits) != 1 || len(d.Children) != 1 || d.Children[0].Name != "Tobi Bello" {
		t.Fatalf("status: %+v %v", d, err)
	}
	_, err = s.SendDeleteCode(ctx, w.user)
	wantCode(t, err, "visit_upcoming")
	exec(t, `UPDATE consults SET status = 'cancelled' WHERE id = $1`, visit)

	if _, err := s.SendDeleteCode(ctx, w.user); err != nil || codes.sent != 1 {
		t.Fatalf("code: %v", err)
	}
	_, err = s.RequestDeletion(ctx, w.user, here, "111111")
	wantCode(t, err, "wrong_code")
	d, err = s.RequestDeletion(ctx, w.user, here, "246810")
	if err != nil || d.Status != "deletion_pending" || d.CloseOn == nil || !d.CloseOn.Equal(c.now().Add(Grace)) {
		t.Fatalf("request: %+v %v", d, err)
	}
	if one[bool](t, `SELECT revoked_at IS NULL FROM sessions WHERE id = $1`, here) == false ||
		one[bool](t, `SELECT revoked_at IS NOT NULL FROM sessions WHERE id = $1`, other) == false {
		t.Fatal("sessions: want this one kept, the other signed out")
	}
	_, err = s.RequestDeletion(ctx, w.user, here, "246810")
	wantCode(t, err, "deletion_pending")

	// Undo, then ask again.
	if d, err = s.KeepAccount(ctx, w.user); err != nil || d.Status != "active" || d.CloseOn != nil {
		t.Fatalf("keep: %+v %v", d, err)
	}
	_, err = s.KeepAccount(ctx, w.user)
	wantCode(t, err, "not_pending")
	if _, err = s.RequestDeletion(ctx, w.user, here, "246810"); err != nil {
		t.Fatal(err)
	}

	// A copy made while pending goes when the account closes.
	x, err := s.RequestExport(ctx, w.user, "pdf", "")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := s.MakeExports(ctx); err != nil {
		t.Fatal(err)
	}
	key := one[string](t, `SELECT f.storage_key FROM data_exports x JOIN files f ON f.id = x.file_id WHERE x.id = $1`, x.ID)

	// Not yet: still inside the 30 days.
	if n, err := s.CloseAccounts(ctx); err != nil || n != 0 {
		t.Fatalf("early close: %d %v", n, err)
	}
	c.add(Grace + time.Minute)
	if n, err := s.CloseAccounts(ctx); err != nil || n != 1 {
		t.Fatalf("close: %d %v", n, err)
	}
	if one[string](t, `SELECT status::text FROM users WHERE id = $1`, w.user) != "deleted" ||
		one[bool](t, `SELECT phone IS NULL AND email IS NULL FROM users WHERE id = $1`, w.user) == false {
		t.Fatal("user not closed")
	}
	if n := one[int](t, `SELECT count(*) FROM patients WHERE id IN ($1, $2) AND user_id IS NULL AND closed_at IS NOT NULL`, w.patient, w.child); n != 2 {
		t.Fatalf("closed records: %d", n)
	}
	for q, arg := range map[string]string{
		`SELECT count(*) FROM sessions WHERE user_id = $1`:                                     w.user,
		`SELECT count(*) FROM notifications WHERE user_id = $1`:                                w.user,
		`SELECT count(*) FROM data_exports WHERE user_id = $1`:                                 w.user,
		`SELECT count(*) FROM reminders WHERE patient_id = $1`:                                 w.patient,
		`SELECT count(*) FROM patient_guardians WHERE guardian_id = $1 AND revoked_at IS NULL`: w.patient,
	} {
		if n := one[int](t, q, arg); n != 0 {
			t.Fatalf("%s left %d", q, n)
		}
	}
	if _, err := store.Get(ctx, key); !errors.Is(err, storage.ErrNotFound) {
		t.Fatalf("export file kept: %v", err)
	}
	// Kept for the law: the clinical record and the access log.
	if one[int](t, `SELECT count(*) FROM allergies WHERE patient_id = $1`, w.patient) != 1 ||
		one[int](t, `SELECT count(*) FROM consult_notes WHERE consult_id = $1`, w.consult) != 1 ||
		one[int](t, `SELECT count(*) FROM access_log WHERE patient_id = $1`, w.patient) < 1 {
		t.Fatal("clinical record or access log lost")
	}
	// The phone can sign up again as a new person; the old account stays closed.
	if n, err := s.CloseAccounts(ctx); err != nil || n != 0 {
		t.Fatalf("second close: %d %v", n, err)
	}
	_, err = s.DeletionStatus(ctx, w.user)
	wantCode(t, err, "session_ended")
}
