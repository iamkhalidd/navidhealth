package admin

import (
	"bytes"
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
	ip       = netip.MustParseAddr("10.0.0.9")
)

type clock struct {
	mu sync.Mutex
	t  time.Time
}

func (c *clock) now() time.Time  { c.mu.Lock(); defer c.mu.Unlock(); return c.t }
func (c *clock) set(t time.Time) { c.mu.Lock(); c.t = t; c.mu.Unlock() }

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
	c := &clock{t: time.Now().UTC().Truncate(time.Second)}
	return New(pool, c.now), c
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

func newAdmin(t *testing.T, name string, totp bool) string {
	t.Helper()
	id := one[string](t, `INSERT INTO users (role, email, phone, password_hash, display_name, admin_role) VALUES ('admin', $1, $2, 'test-only', $3, 'super') RETURNING id`,
		"admin"+digits(10)+"@test.navid", "+23480"+digits(8), name)
	if totp {
		exec(t, `UPDATE users SET totp_enabled_at = now() WHERE id = $1`, id)
	}
	return id
}

func newApplicant(t *testing.T, name string) string {
	t.Helper()
	id := one[string](t, `INSERT INTO users (role, phone, password_hash) VALUES ('doctor', $1, 'test-only') RETURNING id`, "+23482"+digits(8))
	exec(t, `INSERT INTO doctors (user_id, folio_number, full_name, specialty, fee_kobo, years) VALUES ($1, $2, $3, 'Paediatrics', 1500000, 9)`,
		id, "MDCN/T"+digits(8), name)
	return id
}

func allChecks(pass bool) map[string]bool {
	m := map[string]bool{}
	for _, c := range Checks {
		m[c.Key] = pass
	}
	return m
}

func TestAdminNeedsTOTP(t *testing.T) {
	s, _ := setup(t)
	ctx := context.Background()
	_, err := s.hasTOTP(ctx, newAdmin(t, "No App", false))
	wantCode(t, err, "totp_required")
	if _, err := s.hasTOTP(ctx, newAdmin(t, "Has App", true)); err != nil {
		t.Fatal(err)
	}
	doc := newApplicant(t, "Not Admin")
	exec(t, `UPDATE users SET totp_enabled_at = now() WHERE id = $1`, doc)
	_, err = s.hasTOTP(ctx, doc)
	wantCode(t, err, "totp_required")
}

func TestDoctorReview(t *testing.T) {
	s, c := setup(t)
	ctx := context.Background()
	a1, a2 := newAdmin(t, "Funke Adebayo", true), newAdmin(t, "Tunde Bello", true)

	// The first month starts at the first approval ever; make sure there is one.
	first := one[*time.Time](t, `SELECT min(created_at) FROM doctor_reviews WHERE decision = 'approved'`)
	if first == nil {
		seed := newApplicant(t, "Seed Doctor")
		exec(t, `INSERT INTO doctor_reviews (doctor_id, admin_id, decision, checks, created_at) VALUES ($1, $2, 'approved', '{}', $3)`, seed, a1, c.now())
		v := c.now()
		first = &v
	}
	c.set(first.Add(time.Hour)) // inside the first month: two approvals

	d1 := newApplicant(t, "Chiamaka Eze")
	_, err := s.Review(ctx, a1, d1, ReviewInput{Decision: "maybe", Checks: allChecks(true)}, ip)
	wantCode(t, err, "bad_decision")
	_, err = s.Review(ctx, a1, d1, ReviewInput{Decision: "approved", Checks: map[string]bool{"mdcn_register": true}}, ip)
	wantCode(t, err, "checks_required")
	extra := allChecks(true)
	extra["vibes"] = true
	_, err = s.Review(ctx, a1, d1, ReviewInput{Decision: "approved", Checks: extra}, ip)
	wantCode(t, err, "bad_check")
	failing := allChecks(true)
	failing["indemnity"] = false
	_, err = s.Review(ctx, a1, d1, ReviewInput{Decision: "approved", Checks: failing}, ip)
	wantCode(t, err, "checks_not_passed")
	_, err = s.Review(ctx, a1, d1, ReviewInput{Decision: "rejected", Checks: failing}, ip)
	wantCode(t, err, "reason_required")
	_, err = s.Review(ctx, a1, "nope", ReviewInput{Decision: "approved", Checks: allChecks(true)}, ip)
	wantCode(t, err, "not_found")

	r, err := s.Review(ctx, a1, d1, ReviewInput{Decision: "approved", Checks: allChecks(true), Reason: "ignored"}, ip)
	if err != nil || r.Status != "applied" || r.Approvals != 1 || r.Needs != 2 || !strings.Contains(r.Message, "Funke Adebayo") {
		t.Fatalf("first approval: %+v %v", r, err)
	}
	_, err = s.Review(ctx, a1, d1, ReviewInput{Decision: "approved", Checks: allChecks(true)}, ip)
	wantCode(t, err, "already_approved")

	list, err := s.Applicants(ctx, a1)
	if err != nil || len(list.Checks) != 5 {
		t.Fatalf("applicants: %v", err)
	}
	var seen bool
	for _, a := range list.Applicants {
		if a.ID == d1 {
			seen = true
			if a.Name != "Dr. Chiamaka Eze" || a.Approvals != 1 || a.Needs != 2 || !a.YouApproved || !a.Checks["indemnity"] {
				t.Fatalf("applicant row: %+v", a)
			}
		}
	}
	if !seen {
		t.Fatal("applicant missing from the queue")
	}
	if l2, _ := s.Applicants(ctx, a2); func() bool {
		for _, a := range l2.Applicants {
			if a.ID == d1 {
				return a.YouApproved
			}
		}
		return true
	}() {
		t.Fatal("second admin shouldn't show as approved")
	}

	c.set(c.now().Add(time.Minute))
	r, err = s.Review(ctx, a2, d1, ReviewInput{Decision: "approved", Checks: allChecks(true)}, ip)
	if err != nil || r.Status != "approved" || r.Approvals != 2 {
		t.Fatalf("second approval: %+v %v", r, err)
	}
	if st := one[string](t, `SELECT status::text FROM doctors WHERE user_id = $1`, d1); st != "approved" {
		t.Fatalf("doctor status: %s", st)
	}
	if n := one[int](t, `SELECT count(*) FROM notifications WHERE user_id = $1 AND kind = 'account'`, d1); n != 1 {
		t.Fatalf("approval notices: %d", n)
	}
	if n := one[int](t, `SELECT count(*) FROM access_log WHERE record_id = $1 AND area = 'application' AND action = 'decision'`, d1); n != 2 {
		t.Fatalf("decision log: %d", n)
	}
	_, err = s.Review(ctx, a1, d1, ReviewInput{Decision: "rejected", Checks: allChecks(true), Reason: "late"}, ip)
	wantCode(t, err, "not_waiting")

	// Asking for more resets the round: approvals before it don't count.
	d2 := newApplicant(t, "Yusuf Abdullahi")
	c.set(c.now().Add(time.Minute))
	if _, err := s.Review(ctx, a1, d2, ReviewInput{Decision: "approved", Checks: allChecks(true)}, ip); err != nil {
		t.Fatal(err)
	}
	c.set(c.now().Add(time.Minute))
	r, err = s.Review(ctx, a2, d2, ReviewInput{Decision: "asked_more", Checks: failing, Reason: "Medical indemnity cover"}, ip)
	if err != nil || r.Status != "more_info" || !strings.Contains(r.Message, "indemnity") {
		t.Fatalf("ask more: %+v %v", r, err)
	}
	c.set(c.now().Add(time.Minute))
	r, err = s.Review(ctx, a1, d2, ReviewInput{Decision: "approved", Checks: allChecks(true)}, ip)
	if err != nil || r.Status != "more_info" || r.Approvals != 1 {
		t.Fatalf("approval after ask: %+v %v", r, err)
	}

	// After the first month one approval is enough.
	c.set(first.Add(FirstMonth + 24*time.Hour))
	d3 := newApplicant(t, "Ola Ogunleye")
	r, err = s.Review(ctx, a1, d3, ReviewInput{Decision: "approved", Checks: allChecks(true)}, ip)
	if err != nil || r.Status != "approved" || r.Needs != 1 {
		t.Fatalf("later approval: %+v %v", r, err)
	}

	d4 := newApplicant(t, "Ngozi Ibe")
	r, err = s.Review(ctx, a1, d4, ReviewInput{Decision: "rejected", Checks: failing, Reason: "Not on the MDCN register"}, ip)
	if err != nil || r.Status != "rejected" {
		t.Fatalf("reject: %+v %v", r, err)
	}
	if why := one[string](t, `SELECT reason FROM access_log WHERE record_id = $1 ORDER BY id DESC LIMIT 1`, d4); why != "Not on the MDCN register" {
		t.Fatalf("logged reason: %q", why)
	}
}

func TestPartners(t *testing.T) {
	s, _ := setup(t)
	ctx := context.Background()
	a := newAdmin(t, "Funke Adebayo", true)

	_, err := s.AddPartner(ctx, a, NewPartner{Type: "clinic", Name: "X", Area: "Yaba"}, ip)
	wantCode(t, err, "bad_type")
	_, err = s.AddPartner(ctx, a, NewPartner{Type: "lab", Name: " ", Area: "Yaba"}, ip)
	wantCode(t, err, "name_required")
	p, err := s.AddPartner(ctx, a, NewPartner{Type: "lab", Name: "Synlab Yaba " + digits(4), Area: "Yaba", Phone: "0803 555 0100"}, ip)
	if err != nil || p.Status != "pending" || len(p.Missing) != 4 || p.Phone == nil {
		t.Fatalf("add: %+v %v", p, err)
	}

	active := "active"
	paused := "paused"
	_, err = s.UpdatePartner(ctx, a, p.ID, PartnerChange{Status: &active}, ip)
	wantCode(t, err, "partner_incomplete")
	_, err = s.UpdatePartner(ctx, a, p.ID, PartnerChange{Status: &paused, Reason: "x"}, ip)
	wantCode(t, err, "not_active")
	_, err = s.UpdatePartner(ctx, a, p.ID, PartnerChange{Received: &[]string{"licence", "selfie"}}, ip)
	wantCode(t, err, "bad_item")

	got := []string{"licence", "superintendent", "payout"}
	p, err = s.UpdatePartner(ctx, a, p.ID, PartnerChange{Received: &got}, ip)
	if err != nil || p.Status != "pending" || len(p.Missing) != 1 || p.Missing[0] != "test_scan" {
		t.Fatalf("three in: %+v %v", p, err)
	}
	got = append(got, "test_scan", "licence")
	p, err = s.UpdatePartner(ctx, a, p.ID, PartnerChange{Received: &got, Status: &active}, ip)
	if err != nil || p.Status != "active" || len(p.Received) != 4 || len(p.Missing) != 0 {
		t.Fatalf("activate: %+v %v", p, err)
	}
	fewer := []string{"licence"}
	_, err = s.UpdatePartner(ctx, a, p.ID, PartnerChange{Received: &fewer}, ip)
	wantCode(t, err, "partner_incomplete")

	_, err = s.UpdatePartner(ctx, a, p.ID, PartnerChange{Status: &paused}, ip)
	wantCode(t, err, "reason_required")
	p, err = s.UpdatePartner(ctx, a, p.ID, PartnerChange{Status: &paused, Reason: "Wrong results reported"}, ip)
	if err != nil || p.Status != "paused" || p.PausedReason == nil {
		t.Fatalf("pause: %+v %v", p, err)
	}
	// Paused: gone from what patients see.
	if n := one[int](t, `SELECT count(*) FROM partners WHERE id = $1 AND status = 'active'`, p.ID); n != 0 {
		t.Fatal("paused partner still active")
	}
	p, err = s.UpdatePartner(ctx, a, p.ID, PartnerChange{Status: &active}, ip)
	if err != nil || p.Status != "active" || p.PausedReason != nil {
		t.Fatalf("resume: %+v %v", p, err)
	}

	labs, err := s.Partners(ctx, "lab")
	if err != nil || len(labs) == 0 {
		t.Fatalf("list: %v", err)
	}
	for _, l := range labs {
		if l.Type != "lab" {
			t.Fatalf("filter let in %s", l.Type)
		}
	}
	_, err = s.Partners(ctx, "spa")
	wantCode(t, err, "bad_type")
	if n := one[int](t, `SELECT count(*) FROM access_log WHERE record_id = $1 AND area = 'partner'`, p.ID); n < 4 {
		t.Fatalf("partner log: %d", n)
	}
}

type world struct{ patientUser, patient, navid, doctor, consult string }

func newWorld(t *testing.T, now time.Time) world {
	t.Helper()
	var w world
	w.doctor = one[string](t, `INSERT INTO users (role, phone, password_hash) VALUES ('doctor', $1, 'test-only') RETURNING id`, "+23482"+digits(8))
	exec(t, `INSERT INTO doctors (user_id, folio_number, full_name, specialty, fee_kobo, status, approved_at)
		VALUES ($1, $2, 'Kemi Adeyemi', 'Cardiology', 2500000, 'approved', now())`, w.doctor, "MDCN/T"+digits(8))
	w.patientUser = one[string](t, `INSERT INTO users (role, phone) VALUES ('patient', $1) RETURNING id`, "+23480355"+digits(5))
	w.navid = "NV-T" + digits(8)
	w.patient = one[string](t, `INSERT INTO patients (user_id, navid_id, full_name) VALUES ($1, $2, 'Chidi Nnamdi') RETURNING id`, w.patientUser, w.navid)
	start := now.Add(-26 * time.Hour)
	w.consult = one[string](t, `INSERT INTO consults (patient_id, doctor_id, booked_by, mode, status, during, reason, price_kobo)
		VALUES ($1, $2, $3, 'video', 'no_show', tstzrange($4, $5), 'Chest pain', 2500000) RETURNING id`,
		w.patient, w.doctor, w.patientUser, start, start.Add(20*time.Minute))
	return w
}

func pay(t *testing.T, w world, kobo int64) string {
	t.Helper()
	return one[string](t, `INSERT INTO payments (consult_id, payer_id, method, status, amount_kobo, reference, provider, paid_at, paid_with)
		VALUES ($1, $2, 'card', 'paid', $3, $4, 'paystack', now(), 'Visa •••• 4081') RETURNING id`, w.consult, w.patientUser, kobo, "NVT-"+digits(10))
}

func TestSupportAndRefunds(t *testing.T) {
	s, c := setup(t)
	ctx := context.Background()
	a1, a2 := newAdmin(t, "Funke Adebayo", true), newAdmin(t, "Tunde Bello", true)
	w := newWorld(t, c.now())
	big := pay(t, w, 2_500_000) // ₦25,000
	small := pay(t, w, 800_000) // ₦8,000

	tk := one[string](t, `INSERT INTO support_tickets (user_id, kind, subject, consult_id, payment_id) VALUES ($1, 'refund', 'Specialist never joined the call', $2, $3) RETURNING id`,
		w.patientUser, w.consult, big)
	exec(t, `INSERT INTO ticket_messages (ticket_id, author_id, body) VALUES ($1, $2, 'I waited 30 minutes and nobody came.')`, tk, w.patientUser)

	list, err := s.Tickets(ctx, "refunds", "")
	if err != nil {
		t.Fatal(err)
	}
	var row *TicketRow
	for _, x := range list {
		if x.ID == tk {
			row = x
		}
	}
	if row == nil || row.Who != "Chidi Nnamdi" || row.Number < 4400 || !strings.HasPrefix(row.Contact, "Patient · +234 803 ••• ") || row.LastAt == nil {
		t.Fatalf("ticket row: %+v", row)
	}
	_, err = s.Tickets(ctx, "spam", "")
	wantCode(t, err, "bad_filter")

	d, err := s.Ticket(ctx, a1, tk, ip)
	if err != nil || d.PriceKobo == nil || *d.PriceKobo != 2_500_000 || len(d.Messages) != 1 || d.Messages[0].Staff {
		t.Fatalf("detail: %+v %v", d, err)
	}
	facts := map[string]string{}
	for _, f := range d.Facts {
		facts[f.Label] = f.Value
	}
	if facts["Paid"] != "₦25,000 · Visa •••• 4081" || facts["Doctor joined"] != "No" || facts["Doctor"] != "Dr. Kemi Adeyemi" {
		t.Fatalf("facts: %+v", facts)
	}
	if n := one[int](t, `SELECT count(*) FROM access_log WHERE record_id = $1 AND area = 'support' AND action = 'view' AND patient_id = $2`, tk, w.patient); n != 1 {
		t.Fatalf("view log: %d", n)
	}

	// Replies: never about card details; a reply tells the person, a note doesn't.
	_, err = s.Reply(ctx, a1, tk, ReplyInput{Body: "Please send your card number so we can check."}, ip)
	wantCode(t, err, "no_card_details")
	_, err = s.Reply(ctx, a1, tk, ReplyInput{Body: "Is it 4081 2222 3333 4444?"}, ip)
	wantCode(t, err, "no_card_details")
	_, err = s.Reply(ctx, a1, tk, ReplyInput{Body: "  "}, ip)
	wantCode(t, err, "body_required")
	m, err := s.Reply(ctx, a1, tk, ReplyInput{Body: "Sorry about this. We're refunding you in full."}, ip)
	if err != nil || m.From != "Funke Adebayo" || !m.Staff {
		t.Fatalf("reply: %+v %v", m, err)
	}
	if _, err := s.Reply(ctx, a2, tk, ReplyInput{Body: "Doctor no-show confirmed on the call log.", Internal: true}, ip); err != nil {
		t.Fatal(err)
	}
	if n := one[int](t, `SELECT count(*) FROM notifications WHERE user_id = $1`, w.patientUser); n != 1 {
		t.Fatalf("reply notices: %d", n)
	}
	if st := one[string](t, `SELECT status::text || ':' || (assigned_to = $2)::text FROM support_tickets WHERE id = $1`, tk, a1); st != "waiting:true" {
		t.Fatalf("after reply: %s", st)
	}

	// Refunds: up to ₦20,000 goes at once; more needs a second admin.
	_, err = s.RequestRefund(ctx, a1, NewRefund{PaymentID: small, AmountKobo: 800_000}, ip)
	wantCode(t, err, "reason_required")
	_, err = s.RequestRefund(ctx, a1, NewRefund{PaymentID: small, AmountKobo: 900_000, Reason: "Call dropped"}, ip)
	wantCode(t, err, "too_much")
	r1, err := s.RequestRefund(ctx, a1, NewRefund{PaymentID: small, AmountKobo: 800_000, Reason: "Call dropped"}, ip)
	if err != nil || r1.Status != "approved" || r1.ApprovedBy == nil || r1.NeedsSecond || r1.Amount != "₦8,000" {
		t.Fatalf("small refund: %+v %v", r1, err)
	}
	r2, err := s.RequestRefund(ctx, a1, NewRefund{PaymentID: big, TicketID: tk, AmountKobo: 2_500_000, Reason: "Doctor no-show"}, ip)
	if err != nil || r2.Status != "awaiting_second_approval" || !r2.NeedsSecond || r2.TicketID == nil {
		t.Fatalf("big refund: %+v %v", r2, err)
	}
	_, err = s.ApproveRefund(ctx, a1, r2.ID, ip)
	wantCode(t, err, "needs_second_admin")
	waiting, err := s.Refunds(ctx, "")
	if err != nil || !hasRefund(waiting, r2.ID) {
		t.Fatalf("waiting list: %v", err)
	}
	r2, err = s.ApproveRefund(ctx, a2, r2.ID, ip)
	if err != nil || r2.Status != "approved" || r2.SecondBy == nil || *r2.SecondBy != "Tunde Bello" {
		t.Fatalf("second approval: %+v %v", r2, err)
	}
	_, err = s.ApproveRefund(ctx, a2, r2.ID, ip)
	wantCode(t, err, "not_waiting")
	_, err = s.RequestRefund(ctx, a2, NewRefund{PaymentID: big, AmountKobo: 100, Reason: "again"}, ip)
	wantCode(t, err, "too_much")
	if n := one[int](t, `SELECT count(*) FROM ticket_messages WHERE ticket_id = $1 AND internal`, tk); n != 2 {
		t.Fatalf("internal notes: %d", n)
	}

	// A big refund the system queued needs two admins; one can turn it down.
	third := pay(t, w, 3_000_000)
	r3 := one[string](t, `INSERT INTO refunds (payment_id, amount_kobo, reason, status, requested_by) VALUES ($1, 3000000, 'Doctor cancelled', 'requested', $2) RETURNING id`, third, w.doctor)
	x, err := s.ApproveRefund(ctx, a1, r3, ip)
	if err != nil || x.Status != "awaiting_second_approval" {
		t.Fatalf("first of two: %+v %v", x, err)
	}
	_, err = s.RejectRefund(ctx, a2, r3, "", ip)
	wantCode(t, err, "reason_required")
	x, err = s.RejectRefund(ctx, a2, r3, "Already rebooked for free", ip)
	if err != nil || x.Status != "rejected" || x.RejectReason == nil {
		t.Fatalf("reject: %+v %v", x, err)
	}
	if n := one[int](t, `SELECT count(*) FROM access_log WHERE area = 'payment' AND action = 'decision' AND patient_id = $1`, w.patient); n != 5 {
		t.Fatalf("refund log: %d", n)
	}

	// Clinical complaints go to the medical director and stay escalated.
	cl := one[string](t, `INSERT INTO support_tickets (user_id, kind, subject, consult_id) VALUES ($1, 'complaint', 'Feel dizzy on the new tablet', $2) RETURNING id`, w.patientUser, w.consult)
	clinical := "clinical_complaint"
	row, err = s.UpdateTicket(ctx, a1, cl, TicketChange{Kind: &clinical, AssignToMe: true}, ip)
	if err != nil || row.Status != "escalated" || !row.Clinical || row.AssignedTo == nil {
		t.Fatalf("escalate: %+v %v", row, err)
	}
	open := "open"
	_, err = s.UpdateTicket(ctx, a1, cl, TicketChange{Status: &open}, ip)
	wantCode(t, err, "clinical_escalated")
	done := "resolved"
	row, err = s.UpdateTicket(ctx, a1, cl, TicketChange{Status: &done, Unassign: true}, ip)
	if err != nil || row.Status != "resolved" || row.AssignedTo != nil {
		t.Fatalf("resolve: %+v %v", row, err)
	}
	_ = c
}

func hasRefund(list []*Refund, id string) bool {
	for _, r := range list {
		if r.ID == id {
			return true
		}
	}
	return false
}

func TestOverviewAndAudit(t *testing.T) {
	s, c := setup(t)
	ctx := context.Background()
	a := newAdmin(t, "Funke Adebayo", true)
	w := newWorld(t, c.now())
	exec(t, `UPDATE consults SET created_at = $2 WHERE id = $1`, w.consult, c.now().Add(-time.Hour))
	pay(t, w, 800_000)

	o, err := s.Overview(ctx, "week")
	if err != nil || len(o.KPIs) != 5 || len(o.Funnel) != 4 || len(o.Queues) != 5 || o.Period != "week" {
		t.Fatalf("overview: %+v %v", o, err)
	}
	if o.Funnel[0].Count < 1 || o.Funnel[1].Count < 1 || o.KPIs[1].Value == nil || o.KPIs[3].Value == nil {
		t.Fatalf("numbers: %+v", o)
	}
	for i := 1; i < len(o.Funnel); i++ {
		if o.Funnel[i].Count > o.Funnel[i-1].Count {
			t.Fatalf("funnel goes up at %s: %+v", o.Funnel[i].Step, o.Funnel)
		}
	}
	if _, err := s.Overview(ctx, ""); err != nil {
		t.Fatal(err)
	}
	_, err = s.Overview(ctx, "year")
	wantCode(t, err, "bad_period")

	exec(t, `INSERT INTO access_log (actor_id, actor_role, patient_id, area, action, record_type, record_id, reason)
		VALUES ($1, 'doctor', $2, 'chart', 'emergency', 'chart', $2, '=HYPERLINK("x")')`, w.doctor, w.patient)
	page, err := s.Audit(ctx, a, AuditFilter{PatientID: strings.ToLower(w.navid)}, ip)
	if err != nil || len(page.Entries) != 1 || page.Entries[0].Actor != "Dr. Kemi Adeyemi" || *page.Entries[0].NavidID != w.navid {
		t.Fatalf("audit: %+v %v", page, err)
	}
	page, err = s.Audit(ctx, a, AuditFilter{ActorID: a}, ip)
	if err != nil || len(page.Entries) != 1 || page.Entries[0].Area != "audit_log" || page.Entries[0].Actor != "Funke Adebayo" {
		t.Fatalf("own view logged: %+v %v", page, err)
	}
	_, err = s.Audit(ctx, a, AuditFilter{Area: "kitchen"}, ip)
	wantCode(t, err, "bad_area")
	_, err = s.Audit(ctx, a, AuditFilter{From: "27/11/2026"}, ip)
	wantCode(t, err, "bad_date")

	var buf bytes.Buffer
	n, err := s.AuditCSV(ctx, a, AuditFilter{PatientID: w.patient, Area: "chart"}, ip, &buf)
	if err != nil || n != 1 {
		t.Fatalf("csv: %d %v", n, err)
	}
	lines := strings.Split(strings.TrimSpace(buf.String()), "\n")
	if len(lines) != 2 || !strings.HasPrefix(lines[0], "id,at,actor") || !strings.Contains(lines[1], `'=HYPERLINK`) {
		t.Fatalf("csv body: %q", buf.String())
	}
	if n := one[int](t, `SELECT count(*) FROM access_log WHERE actor_id = $1 AND area = 'audit_log' AND action = 'export'`, a); n != 1 {
		t.Fatalf("export log: %d", n)
	}
}

func TestHelpers(t *testing.T) {
	p := "+2348035550142"
	if got := maskPhone(&p); got != "+234 803 ••• 0142" {
		t.Fatalf("mask: %q", got)
	}
	if naira(2_500_050) != "₦25,000.50" || naira(100) != "₦1" || withCommas(15400) != "15,400" {
		t.Fatalf("naira: %s %s %s", naira(2_500_050), naira(100), withCommas(15400))
	}
	if biggestDrop([]FunnelStep{{"a", 100}, {"b", 95}, {"c", 70}, {"d", 68}}) != 2 {
		t.Fatal("biggest drop")
	}
	if safeCell("-1") != "'-1" || safeCell("ok") != "ok" {
		t.Fatal("safe cell")
	}
}
