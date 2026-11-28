package booking

import (
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"math/big"
	"os"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/navid/backend/internal/platform/database"
	"github.com/navid/backend/internal/platform/httpx"
)

// These need a real Postgres: set TEST_DATABASE_URL. Each test makes its own
// doctor and patients, so they can share a database.

var (
	poolOnce sync.Once
	pool     *pgxpool.Pool
	poolErr  error
)

type clock struct {
	mu sync.Mutex
	t  time.Time
}

func (c *clock) now() time.Time      { c.mu.Lock(); defer c.mu.Unlock(); return c.t }
func (c *clock) set(t time.Time)     { c.mu.Lock(); c.t = t; c.mu.Unlock() }
func (c *clock) add(d time.Duration) { c.set(c.now().Add(d)) }

func setup(t *testing.T) (*Service, *clock) {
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
	// Monday 30 Nov 2026, 07:00 WAT.
	clk := &clock{t: at("2026-11-30 07:00").UTC()}
	return New(pool, clk.now), clk
}

func digits(n int) string {
	var s string
	for range n {
		d, _ := rand.Int(rand.Reader, big.NewInt(10))
		s += d.String()
	}
	return s
}

func newPatient(t *testing.T, name string) (userID, patientID string) {
	t.Helper()
	ctx := context.Background()
	if err := pool.QueryRow(ctx, `INSERT INTO users (role, phone) VALUES ('patient', $1) RETURNING id`,
		"+23481"+digits(8)).Scan(&userID); err != nil {
		t.Fatal(err)
	}
	if err := pool.QueryRow(ctx, `INSERT INTO patients (user_id, navid_id, full_name) VALUES ($1, $2, $3) RETURNING id`,
		userID, "NV-T"+digits(8), name).Scan(&patientID); err != nil {
		t.Fatal(err)
	}
	return
}

// newDoctor makes an approved doctor who works Mondays 09:00-12:00 WAT in 20 minute slots.
func newDoctor(t *testing.T, s *Service, name string) string {
	t.Helper()
	ctx := context.Background()
	var id string
	if err := pool.QueryRow(ctx, `INSERT INTO users (role, phone, password_hash) VALUES ('doctor', $1, 'test-only') RETURNING id`,
		"+23482"+digits(8)).Scan(&id); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO doctors (user_id, folio_number, full_name, specialty, fee_kobo, status, approved_at)
		VALUES ($1, $2, $3, 'General practice', 1500000, 'approved', now())`, id, "MDCN/T"+digits(8), name); err != nil {
		t.Fatal(err)
	}
	if _, err := s.SetAvailability(ctx, id, []Hours{{1, "09:00", "12:00", 20}}); err != nil {
		t.Fatal(err)
	}
	return id
}

func wantCode(t *testing.T, err error, code string) {
	t.Helper()
	var he *httpx.Error
	if !errors.As(err, &he) || he.Code != code {
		t.Fatalf("want error %q, got %v", code, err)
	}
}

func book(s *Service, user, doctor, start string) (*Consult, bool, error) {
	return s.Book(context.Background(), user, BookInput{
		DoctorID: doctor, Mode: "video", Start: at(start), Reason: "Headache for three days",
	})
}

func TestSlotsAndBooking(t *testing.T) {
	s, clk := setup(t)
	ctx := context.Background()
	doc := newDoctor(t, s, "Ada Test "+digits(6))
	ayo, _ := newPatient(t, "Ayo Bello")
	kemi, _ := newPatient(t, "Kemi Ade")

	slots, err := s.Slots(ctx, doc, time.Time{}, at("2026-11-30 23:00"), "video")
	if err != nil || len(slots) != 9 {
		t.Fatalf("slots: %v %d", err, len(slots))
	}

	c, created, err := book(s, ayo, doc, "2026-11-30 09:20")
	if err != nil || !created || c.Status != "held" || c.HoldExpiresAt == nil || c.PriceKobo != 1_550_000 {
		t.Fatalf("book: %v %+v", err, c)
	}
	// Tapping again gives the same hold back.
	again, created, err := book(s, ayo, doc, "2026-11-30 09:20")
	if err != nil || created || again.ID != c.ID {
		t.Fatalf("retry: %v %v", err, created)
	}
	// Someone else can't take it, and it's gone from the slot list.
	_, _, err = book(s, kemi, doc, "2026-11-30 09:20")
	wantCode(t, err, "slot_taken")
	slots, _ = s.Slots(ctx, doc, time.Time{}, at("2026-11-30 23:00"), "")
	if len(slots) != 8 {
		t.Fatalf("after hold: %d slots", len(slots))
	}

	// Bad times.
	_, _, err = book(s, kemi, doc, "2026-11-30 09:25")
	wantCode(t, err, "slot_not_offered")
	_, _, err = book(s, kemi, doc, "2026-12-01 09:20") // Tuesday, no hours
	wantCode(t, err, "slot_not_offered")
	_, _, err = book(s, kemi, doc, "2027-03-01 09:00")
	wantCode(t, err, "slot_too_far")
	_, _, err = s.Book(ctx, kemi, BookInput{DoctorID: doc, Mode: "video", Start: at("2026-11-30 09:40"), Reason: "x"})
	wantCode(t, err, "bad_reason")
	_, _, err = s.Book(ctx, kemi, BookInput{DoctorID: doc, Mode: "video", Start: at("2026-11-30 09:40"), Reason: "Chest hurts",
		Triage: Triage{RedFlags: []string{"chest_pain"}}})
	wantCode(t, err, "red_flag")

	// After 5 minutes the hold lapses and Kemi can have the slot.
	clk.add(5 * time.Minute)
	if got, _ := s.GetConsult(ctx, ayo, c.ID); got.Status != "expired" {
		t.Fatalf("lapsed hold shows %q", got.Status)
	}
	k, created, err := book(s, kemi, doc, "2026-11-30 09:20")
	if err != nil || !created {
		t.Fatalf("rebook: %v", err)
	}

	// Too soon: 08:55 with a slot at 09:00 is inside the 10 minute lead.
	clk.set(at("2026-11-30 08:55").UTC())
	_, _, err = book(s, ayo, doc, "2026-11-30 09:00")
	wantCode(t, err, "slot_too_soon")

	// Others can't see Kemi's consult.
	_, err = s.GetConsult(ctx, ayo, k.ID)
	wantCode(t, err, "not_found")
	// The doctor can.
	if _, err := s.GetConsult(ctx, doc, k.ID); err != nil {
		t.Fatal(err)
	}
}

func TestHoldLimitAndPatientBusy(t *testing.T) {
	s, _ := setup(t)
	doc := newDoctor(t, s, "Bola Test "+digits(6))
	doc2 := newDoctor(t, s, "Chidi Test "+digits(6))
	u, _ := newPatient(t, "Musa Ali")

	if _, _, err := book(s, u, doc, "2026-11-30 09:00"); err != nil {
		t.Fatal(err)
	}
	// Same patient, same time, another doctor.
	_, _, err := book(s, u, doc2, "2026-11-30 09:00")
	wantCode(t, err, "patient_busy")
	for _, st := range []string{"2026-11-30 09:20", "2026-11-30 09:40"} {
		if _, _, err := book(s, u, doc, st); err != nil {
			t.Fatal(err)
		}
	}
	_, _, err = book(s, u, doc, "2026-11-30 10:00")
	wantCode(t, err, "too_many_holds")
}

func TestGuardianBooking(t *testing.T) {
	s, _ := setup(t)
	ctx := context.Background()
	doc := newDoctor(t, s, "Dayo Test "+digits(6))
	mum, mumPatient := newPatient(t, "Funke Ojo")
	_, child := newPatient(t, "Tobi Ojo")
	stranger, _ := newPatient(t, "Sam Eze")

	in := BookInput{DoctorID: doc, PatientID: child, Mode: "chat", Start: at("2026-11-30 10:00"), Reason: "Fever since last night"}
	_, _, err := s.Book(ctx, mum, in)
	wantCode(t, err, "patient_not_found")

	if _, err := pool.Exec(ctx, `INSERT INTO patient_guardians (patient_id, guardian_id, relation, consent_method) VALUES ($1, $2, 'Child', 'guardian')`,
		child, mumPatient); err != nil {
		t.Fatal(err)
	}
	c, _, err := s.Book(ctx, mum, in)
	if err != nil || c.Patient.ID != child || c.PriceKobo != 900_000+50_000 {
		t.Fatalf("guardian book: %v %+v", err, c)
	}
	_, _, err = s.Book(ctx, stranger, in)
	wantCode(t, err, "patient_not_found")

	page, err := s.ListConsults(ctx, mum, true, 0, "")
	if err != nil || len(page.Consults) != 1 {
		t.Fatalf("list: %v %+v", err, page)
	}
}

func TestCancelRescheduleRate(t *testing.T) {
	s, clk := setup(t)
	ctx := context.Background()
	doc := newDoctor(t, s, "Efe Test "+digits(6))
	u, _ := newPatient(t, "Ngozi Uche")

	c, _, err := book(s, u, doc, "2026-11-30 10:00")
	if err != nil {
		t.Fatal(err)
	}
	// Pretend payment went through (step 4 does this for real).
	if _, err := pool.Exec(ctx, `UPDATE consults SET status = 'booked', hold_expires_at = NULL WHERE id = $1`, c.ID); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO payments (consult_id, payer_id, method, status, amount_kobo, reference, provider, paid_at)
		VALUES ($1, $2, 'card', 'paid', 1550000, $3, 'paystack', now())`, c.ID, u, "NVTEST-"+digits(10)); err != nil {
		t.Fatal(err)
	}

	// Move it to 11:00. The old slot frees up and the payment follows.
	moved, err := s.Reschedule(ctx, u, c.ID, at("2026-11-30 11:00"))
	if err != nil || moved.Status != "booked" || moved.RescheduledFrom == nil || *moved.RescheduledFrom != c.ID {
		t.Fatalf("reschedule: %v %+v", err, moved)
	}
	if old, _ := s.GetConsult(ctx, u, c.ID); old.Status != "cancelled" {
		t.Fatalf("old consult %q", old.Status)
	}
	q, err := s.CancelQuote(ctx, u, moved.ID)
	if err != nil || q.RefundKobo != 1_550_000 {
		t.Fatalf("quote: %v %+v", err, q)
	}

	// 10 minutes before: too late to move, half back on cancel.
	clk.set(at("2026-11-30 10:50").UTC())
	_, err = s.Reschedule(ctx, u, moved.ID, at("2026-11-30 11:40"))
	wantCode(t, err, "too_late_to_move")
	q, err = s.Cancel(ctx, u, moved.ID, "Feeling better")
	if err != nil || q.RefundKobo != 775_000 {
		t.Fatalf("cancel: %v %+v", err, q)
	}
	_, err = s.Cancel(ctx, u, moved.ID, "")
	wantCode(t, err, "cannot_cancel")

	// Rating: only once finished, only once.
	c2, _, err := book(s, u, doc, "2026-11-30 11:40")
	if err != nil {
		t.Fatal(err)
	}
	wantCode(t, s.Rate(ctx, u, c2.ID, 5, ""), "cannot_rate")
	if _, err := pool.Exec(ctx, `UPDATE consults SET status = 'completed' WHERE id = $1`, c2.ID); err != nil {
		t.Fatal(err)
	}
	wantCode(t, s.Rate(ctx, u, c2.ID, 6, ""), "bad_stars")
	if err := s.Rate(ctx, u, c2.ID, 4, "Very kind"); err != nil {
		t.Fatal(err)
	}
	wantCode(t, s.Rate(ctx, u, c2.ID, 5, ""), "already_rated")
	d, err := s.GetDoctor(ctx, doc)
	if err != nil || d.Rating == nil || *d.Rating != 4 || d.RatingCount != 1 {
		t.Fatalf("doctor rating: %v %+v", err, d)
	}

	past, err := s.ListConsults(ctx, u, false, 1, "")
	if err != nil || len(past.Consults) != 1 || past.NextCursor == nil {
		t.Fatalf("past page 1: %v %+v", err, past)
	}
	past2, err := s.ListConsults(ctx, u, false, 10, *past.NextCursor)
	if err != nil || len(past2.Consults) != 2 {
		t.Fatalf("past page 2: %v %d", err, len(past2.Consults))
	}
}

func TestDoctorTools(t *testing.T) {
	s, _ := setup(t)
	ctx := context.Background()
	name := "Fola Test " + digits(6)
	doc := newDoctor(t, s, name)
	u, _ := newPatient(t, "Ife Ola")

	b, err := s.AddBlock(ctx, doc, at("2026-11-30 09:00"), at("2026-11-30 10:00"), "Ward round")
	if err != nil {
		t.Fatal(err)
	}
	_, err = s.AddBlock(ctx, doc, at("2026-11-30 09:30"), at("2026-11-30 10:30"), "")
	wantCode(t, err, "block_overlap")
	_, _, err = book(s, u, doc, "2026-11-30 09:20")
	wantCode(t, err, "slot_taken")
	slots, _ := s.Slots(ctx, doc, time.Time{}, at("2026-11-30 23:00"), "")
	if len(slots) != 6 {
		t.Fatalf("slots with block: %d", len(slots))
	}
	if _, _, err := book(s, u, doc, "2026-11-30 10:00"); err != nil {
		t.Fatal(err)
	}

	sch, err := s.WeekSchedule(ctx, doc, at("2026-12-02 12:00"))
	if err != nil || len(sch.Consults) != 1 || len(sch.Blocks) != 1 || !sch.WeekStart.Equal(at("2026-11-30 00:00")) {
		t.Fatalf("schedule: %v %+v", err, sch)
	}
	if err := s.RemoveBlock(ctx, doc, b.ID); err != nil {
		t.Fatal(err)
	}
	wantCode(t, s.RemoveBlock(ctx, doc, b.ID), "not_found")

	online, fee := true, int64(2_000_000)
	audioOnly := []string{"audio"}
	d, err := s.UpdateDoctorProfile(ctx, doc, DoctorProfileUpdate{Online: &online, FeeKobo: &fee, Modes: &audioOnly})
	if err != nil || !d.Online || len(d.Prices) != 1 || d.Prices[0].TotalKobo != 1_800_000+50_000 {
		t.Fatalf("profile: %v %+v", err, d)
	}
	_, _, err = book(s, u, doc, "2026-11-30 10:20")
	wantCode(t, err, "mode_not_offered")

	page, err := s.ListDoctors(ctx, DoctorFilter{Q: name, AvailableNow: true})
	if err != nil || len(page.Doctors) != 1 || page.Doctors[0].ID != doc {
		t.Fatalf("directory: %v %+v", err, page)
	}
	page, err = s.ListDoctors(ctx, DoctorFilter{Q: name, Mode: "video"})
	if err != nil || len(page.Doctors) != 0 {
		t.Fatalf("mode filter: %v %+v", err, page)
	}
}

func TestDirectoryPaging(t *testing.T) {
	s, _ := setup(t)
	ctx := context.Background()
	tag := "Page" + digits(6)
	for i := range 3 {
		newDoctor(t, s, fmt.Sprintf("%s Doc %d", tag, i))
	}
	var seen []string
	cursor := ""
	for {
		page, err := s.ListDoctors(ctx, DoctorFilter{Q: tag, Limit: 2, Cursor: cursor})
		if err != nil {
			t.Fatal(err)
		}
		for _, d := range page.Doctors {
			seen = append(seen, d.FullName)
		}
		if page.NextCursor == nil {
			break
		}
		cursor = *page.NextCursor
	}
	if len(seen) != 3 || seen[0] != tag+" Doc 0" || seen[2] != tag+" Doc 2" {
		t.Fatalf("paging: %v", seen)
	}
	_, err := s.ListDoctors(ctx, DoctorFilter{Cursor: "nope"})
	wantCode(t, err, "bad_cursor")
}
