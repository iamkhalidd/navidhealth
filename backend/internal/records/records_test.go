package records

import (
	"context"
	"crypto/rand"
	"encoding/json"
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
	ip       = netip.MustParseAddr("10.0.0.3")
	// 10:00 in Lagos on Monday 30 Nov 2026.
	now = time.Date(2026, 11, 30, 9, 0, 0, 0, time.UTC)
)

type fakeSMS struct {
	mu   sync.Mutex
	sent map[string][]string
}

func (f *fakeSMS) Send(_ context.Context, phone, text string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.sent == nil {
		f.sent = map[string][]string{}
	}
	f.sent[phone] = append(f.sent[phone], text)
	return nil
}

func setup(t *testing.T) (*Service, *fakeSMS) {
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
	sms := &fakeSMS{}
	return New(pool, sms, func() time.Time { return now }), sms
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

type person struct{ user, patient, phone string }

func mkPatient(t *testing.T, name string) person {
	t.Helper()
	p := person{phone: "+23481" + digits(8)}
	p.user = one[string](t, `INSERT INTO users (role, phone) VALUES ('patient', $1) RETURNING id`, p.phone)
	p.patient = one[string](t, `INSERT INTO patients (user_id, navid_id, full_name, date_of_birth, sex)
		VALUES ($1, $2, $3, '1990-05-01', 'female') RETURNING id`, p.user, "NV-T"+digits(8), name)
	return p
}

func newDoctor(t *testing.T) string {
	t.Helper()
	d := one[string](t, `INSERT INTO users (role, phone, password_hash) VALUES ('doctor', $1, 'test-only') RETURNING id`, "+23482"+digits(8))
	exec(t, `INSERT INTO doctors (user_id, folio_number, full_name, specialty, fee_kobo, status, approved_at)
		VALUES ($1, $2, 'Ada Test', 'General practice', 1500000, 'approved', now())`, d, "MDCN/T"+digits(8))
	return d
}

func newConsult(t *testing.T, p person, doctor, status string) string {
	t.Helper()
	start := now.Add(-time.Hour)
	return one[string](t, `INSERT INTO consults (patient_id, doctor_id, booked_by, mode, status, during, reason, price_kobo)
		VALUES ($1, $2, $3, 'video', $4, tstzrange($5, $6), 'Fever', 1500000) RETURNING id`,
		p.patient, doctor, p.user, status, start, start.Add(20*time.Minute))
}

func TestChart(t *testing.T) {
	s, _ := setup(t)
	ctx := context.Background()
	p := mkPatient(t, "Ayo Bello")
	stranger := mkPatient(t, "Someone Else")
	doctor := newDoctor(t)

	// Allergies: drug group match, duplicates, removal rules.
	exec(t, `INSERT INTO drugs (name, kind, doses_mg, max_daily_mg, allergy_group) VALUES ($1, 'tablet', '{500}', 4000, 'penicillin')
		ON CONFLICT (name) DO NOTHING`, "Amoxicillin")
	a, err := s.AddAllergy(ctx, p.user, AllergyInput{Substance: " amoxicillin ", Reaction: ptr("Rash")})
	if err != nil || a.DrugGroup == nil || *a.DrugGroup != "penicillin" || !a.CanRemove {
		t.Fatalf("allergy: %+v %v", a, err)
	}
	_, err = s.AddAllergy(ctx, p.user, AllergyInput{Substance: "AMOXICILLIN"})
	wantCode(t, err, "already_added")
	_, err = s.AddAllergy(ctx, stranger.user, AllergyInput{PatientID: p.patient, Substance: "Peanuts"})
	wantCode(t, err, "patient_not_found")
	wantCode(t, s.RemoveAllergy(ctx, stranger.user, a.ID), "not_found")

	// A doctor without a visit can't see or add; with one they can, and it's logged.
	_, err = s.DoctorChart(ctx, doctor, p.patient, ip)
	wantCode(t, err, "patient_not_found")
	newConsult(t, p, doctor, "completed")
	da, err := s.DoctorAddAllergy(ctx, doctor, AllergyInput{PatientID: p.patient, Substance: "Sulfa drugs"}, ip)
	if err != nil || !da.ByDoctor {
		t.Fatalf("doctor allergy: %+v %v", da, err)
	}
	wantCode(t, s.RemoveAllergy(ctx, p.user, da.ID), "recorded_by_doctor")
	if err := s.RemoveAllergy(ctx, p.user, a.ID); err != nil {
		t.Fatal(err)
	}

	c, err := s.AddCondition(ctx, p.user, ConditionInput{Name: "Hypertension", ICD10: ptr("i10"), Since: ptr("2020-01-01")})
	if err != nil || *c.ICD10 != "I10" || *c.Since != "2020-01-01" {
		t.Fatalf("condition: %+v %v", c, err)
	}
	_, err = s.AddCondition(ctx, p.user, ConditionInput{Name: "Asthma", Since: ptr("2027-01-01")})
	wantCode(t, err, "bad_since")

	// Vitals.
	_, err = s.AddVital(ctx, p.user, VitalInput{Kind: "bp", Value: 120})
	wantCode(t, err, "out_of_range")
	_, err = s.AddVital(ctx, p.user, VitalInput{Kind: "temp", Value: 37, MeasuredAt: ptr(now.Add(time.Hour))})
	wantCode(t, err, "bad_time")
	old := now.Add(-2 * time.Hour)
	if _, err := s.AddVital(ctx, p.user, VitalInput{Kind: "bp", Value: 130, Value2: ptr(85.0), MeasuredAt: &old}); err != nil {
		t.Fatal(err)
	}
	hi, err := s.AddVital(ctx, p.user, VitalInput{Kind: "bp", Value: 190, Value2: ptr(110.0)})
	if err != nil || hi.Flag != "check_soon" || hi.Unit != "mmHg" {
		t.Fatalf("high bp: %+v %v", hi, err)
	}
	vs, err := s.Vitals(ctx, p.user, "", "bp", 0)
	if err != nil || len(vs) != 2 || vs[0].Value != 190 {
		t.Fatalf("vitals: %+v %v", vs, err)
	}

	ch, err := s.DoctorChart(ctx, doctor, p.patient, ip)
	if err != nil || len(ch.Allergies) != 1 || ch.Allergies[0].CanRemove || len(ch.Conditions) != 1 || len(ch.Latest) != 1 ||
		ch.Latest[0].Value != 190 || *ch.Profile.Age != 36 || ch.Counts.Visits != 1 {
		t.Fatalf("doctor chart: %+v %v", ch, err)
	}
	if n := one[int](t, `SELECT count(*) FROM access_log WHERE actor_id = $1 AND patient_id = $2`, doctor, p.patient); n != 2 {
		t.Fatalf("access rows %d", n) // one change, one view
	}
	mine, err := s.Chart(ctx, p.user, "")
	if err != nil || mine.Profile.ID != p.patient || !mine.Allergies[0].ByDoctor {
		t.Fatalf("own chart: %+v %v", mine, err)
	}
}

func TestTodayMedsAndReminders(t *testing.T) {
	s, _ := setup(t)
	ctx := context.Background()
	p := mkPatient(t, "Ayo Bello")
	doctor := newDoctor(t)
	consult := newConsult(t, p, doctor, "completed")
	rx := one[string](t, `INSERT INTO prescriptions (consult_id, patient_id, doctor_id, code, signed_at, valid_until)
		VALUES ($1, $2, $3, $4, $5, $6) RETURNING id`, consult, p.patient, doctor, "RX-T"+digits(8), now.Add(-24*time.Hour), now.AddDate(0, 0, 30))
	item := one[string](t, `INSERT INTO prescription_items (prescription_id, drug_name, dose, frequency, duration_days, quantity, times_per_day)
		VALUES ($1, 'Paracetamol', '500 mg', 'Three times a day', 5, '15 tablets', 3) RETURNING id`, rx)
	done := one[string](t, `INSERT INTO prescription_items (prescription_id, drug_name, dose, frequency, duration_days, quantity)
		VALUES ($1, 'Vitamin C', '100 mg', 'Once a day', 1, '1 tablet') RETURNING id`, rx)

	meds, err := s.TodayMeds(ctx, p.user, "")
	if err != nil || len(meds) != 1 || meds[0].ItemID != item || meds[0].Day != 2 || meds[0].Days != 5 || meds[0].Taken {
		t.Fatalf("today: %+v %v", meds, err)
	}
	_, err = s.SetTaken(ctx, p.user, done, true)
	wantCode(t, err, "not_today")

	// A reminder at 10:00 Lagos fires once; ticking the medicine stops the next one.
	_, err = s.AddReminder(ctx, p.user, ReminderInput{Kind: "medicine", Title: "Paracetamol", Times: []string{"8:00"}})
	wantCode(t, err, "bad_times")
	r, err := s.AddReminder(ctx, p.user, ReminderInput{Kind: "medicine", Title: "Paracetamol", Times: []string{"14:00", "10:00"}, ItemID: &item})
	if err != nil || strings.Join(r.Times, ",") != "10:00,14:00" || len(r.Days) != 7 {
		t.Fatalf("reminder: %+v %v", r, err)
	}
	visit, err := s.AddReminder(ctx, p.user, ReminderInput{Kind: "visit", Title: "Check-up", Times: []string{"10:00"}, Days: []int{2}})
	if err != nil {
		t.Fatal(err)
	}
	n, err := s.SendDueReminders(ctx)
	if err != nil || n != 1 {
		t.Fatalf("sent %d %v", n, err) // Monday: the visit reminder is for Tuesday
	}
	if n, _ := s.SendDueReminders(ctx); n != 0 {
		t.Fatalf("resent %d", n)
	}
	body := one[string](t, `SELECT body FROM notifications WHERE user_id = $1 AND kind = 'reminder'`, p.user)
	if body != "Paracetamol · 10:00" {
		t.Fatalf("body %q", body)
	}
	if _, err := s.SetTaken(ctx, p.user, item, true); err != nil {
		t.Fatal(err)
	}
	s.now = func() time.Time { return now.Add(4 * time.Hour) } // 14:00
	if n, _ := s.SendDueReminders(ctx); n != 0 {
		t.Fatalf("sent after tick %d", n)
	}
	s.now = func() time.Time { return now }

	off := false
	if _, err := s.UpdateReminder(ctx, p.user, visit.ID, ReminderPatch{Active: &off, Days: &[]int{1, 3}}); err != nil {
		t.Fatal(err)
	}
	list, err := s.Reminders(ctx, p.user, "")
	if err != nil || len(list) != 2 || list[1].Active || len(list[1].Days) != 2 {
		t.Fatalf("list: %+v %v", list, err)
	}
	if err := s.DeleteReminder(ctx, p.user, visit.ID); err != nil {
		t.Fatal(err)
	}
	meds, _ = s.TodayMeds(ctx, p.user, "")
	if !meds[0].Taken {
		t.Fatal("tick not saved")
	}
}

func TestLabs(t *testing.T) {
	s, sms := setup(t)
	_ = sms
	ctx := context.Background()
	p := mkPatient(t, "Ayo Bello")
	doctor := newDoctor(t)
	other := newDoctor(t)
	consult := newConsult(t, p, doctor, "completed")
	lab := one[string](t, `INSERT INTO partners (type, name, area, status, received)
		VALUES ('lab', 'Test Lab', 'Yaba', 'active', '{licence,superintendent,payout,test_scan}') RETURNING id`)
	staff := one[string](t, `INSERT INTO users (role, phone, password_hash) VALUES ('lab', $1, 'test-only') RETURNING id`, "+23483"+digits(8))
	exec(t, `INSERT INTO partner_staff (partner_id, user_id) VALUES ($1, $2)`, lab, staff)

	tests, err := s.LabTests(ctx)
	if err != nil || len(tests) < 10 {
		t.Fatalf("tests %d %v", len(tests), err)
	}
	ids := []string{tests[0].ID, tests[1].ID}
	_, err = s.OrderLab(ctx, other, consult, OrderInput{TestIDs: ids, LabID: lab}, ip)
	wantCode(t, err, "consult_not_found")
	_, err = s.OrderLab(ctx, doctor, consult, OrderInput{TestIDs: []string{ids[0], ids[0]}, LabID: lab}, ip)
	wantCode(t, err, "bad_tests")
	o, err := s.OrderLab(ctx, doctor, consult, OrderInput{TestIDs: ids, LabID: lab, Urgent: true, DueBy: ptr("2026-12-02")}, ip)
	if err != nil || !strings.HasPrefix(o.Code, "LAB-") || len(o.Tests) != 2 || o.Status != "ordered" {
		t.Fatalf("order: %+v %v", o, err)
	}
	alert := one[string](t, `SELECT body FROM notifications WHERE user_id = $1 AND kind = 'lab'`, p.user)
	if !strings.Contains(alert, o.Code) || strings.Contains(alert, tests[0].Name) {
		t.Fatalf("order alert %q", alert)
	}

	// The lab types the code loosely, sees the order, sends the result once.
	_, err = s.LabLookup(ctx, p.user, o.Code, ip)
	wantCode(t, err, "not_lab_staff")
	loose := strings.ToLower(strings.ReplaceAll(o.Code, "-", " "))
	v, err := s.LabLookup(ctx, staff, loose, ip)
	if err != nil || v.PatientName != "Ayo Bello" || len(v.Tests) != 2 || v.ResultSent || !v.Urgent {
		t.Fatalf("lookup: %+v %v", v, err)
	}
	_, err = s.SubmitResult(ctx, staff, o.Code, ResultInput{}, ip)
	wantCode(t, err, "result_empty")
	if _, err := s.SubmitResult(ctx, staff, o.Code, ResultInput{Summary: "Hb 6.1 g/dL (low)", Abnormal: true}, ip); err != nil {
		t.Fatal(err)
	}
	_, err = s.SubmitResult(ctx, staff, o.Code, ResultInput{Summary: "again"}, ip)
	wantCode(t, err, "result_exists")
	if n := one[int](t, `SELECT count(*) FROM notifications WHERE user_id = $1 AND kind = 'lab'`, doctor); n != 1 {
		t.Fatalf("doctor alerts %d", n)
	}

	// The patient sees the order but not the result until it's signed.
	labs, err := s.PatientLabs(ctx, p.user, "")
	if err != nil || len(labs) != 1 || labs[0].Status != "with_doctor" || labs[0].Result != nil {
		t.Fatalf("patient before sign: %+v %v", labs, err)
	}
	queue, err := s.DoctorResults(ctx, doctor, "")
	if err != nil || len(queue) != 1 || queue[0].Result == nil || !queue[0].Result.Abnormal {
		t.Fatalf("queue: %+v %v", queue, err)
	}
	rid := queue[0].Result.ID
	_, err = s.SignResult(ctx, other, rid, SignInput{}, ip)
	wantCode(t, err, "not_found")
	_, err = s.SignResult(ctx, doctor, rid, SignInput{Critical: true}, ip)
	wantCode(t, err, "comment_needed")
	signed, err := s.SignResult(ctx, doctor, rid, SignInput{Critical: true, Comment: "Your blood count is low. I will call you today."}, ip)
	if err != nil || signed.Status != "ready" || !signed.Result.Critical {
		t.Fatalf("sign: %+v %v", signed, err)
	}
	_, err = s.SignResult(ctx, doctor, rid, SignInput{}, ip)
	wantCode(t, err, "already_signed")

	urgent := one[string](t, `SELECT title || ' ' || body FROM notifications WHERE user_id = $1 AND kind = 'urgent'`, p.user)
	if strings.Contains(urgent, "Hb") || !strings.Contains(urgent, "speak with you") {
		t.Fatalf("urgent alert %q", urgent)
	}
	if n := one[int](t, `SELECT count(*) FROM notification_deliveries d JOIN notifications n ON n.id = d.notification_id
		WHERE n.user_id = $1 AND n.kind = 'urgent'`, p.user); n != 2 {
		t.Fatalf("urgent deliveries %d", n) // push and SMS
	}
	labs, _ = s.PatientLabs(ctx, p.user, "")
	if labs[0].Status != "ready" || labs[0].Result == nil || *labs[0].Result.Summary != "Hb 6.1 g/dL (low)" {
		t.Fatalf("patient after sign: %+v", labs[0])
	}
	if n := one[int](t, `SELECT count(*) FROM access_log WHERE actor_id = $1 AND area = 'partner'`, staff); n != 2 {
		t.Fatalf("lab access rows %d", n)
	}
	// The order lets the doctor open the chart.
	if _, err := s.DoctorChart(ctx, doctor, p.patient, ip); err != nil {
		t.Fatal(err)
	}
}

func TestFamily(t *testing.T) {
	s, sms := setup(t)
	ctx := context.Background()
	mum := mkPatient(t, "Funmi Bello")
	gran := mkPatient(t, "Grace Bello")

	// A child: consent and a real child's age needed.
	_, err := s.AddMember(ctx, mum.user, MemberInput{Relation: "child", FullName: "Tobi Bello", DateOfBirth: ptr("2019-03-04")})
	wantCode(t, err, "consent_needed")
	_, err = s.AddMember(ctx, mum.user, MemberInput{Relation: "child", FullName: "Tobi Bello", DateOfBirth: ptr("2000-03-04"), Consent: true})
	wantCode(t, err, "not_a_child")
	kid, err := s.AddMember(ctx, mum.user, MemberInput{Relation: "child", FullName: "Tobi Bello", DateOfBirth: ptr("2019-03-04"), Sex: ptr("male"), Consent: true})
	if err != nil || kid.Member == nil || *kid.Member.Age != 7 || kid.Member.HasOwnAccount {
		t.Fatalf("child: %+v %v", kid, err)
	}
	child := kid.Member.PatientID

	// Mum can keep the child's record; a reminder for the child goes to her.
	if _, err := s.AddAllergy(ctx, mum.user, AllergyInput{PatientID: child, Substance: "Peanuts"}); err != nil {
		t.Fatal(err)
	}
	if _, err := s.AddReminder(ctx, mum.user, ReminderInput{PatientID: child, Kind: "visit", Title: "Jabs", Times: []string{"10:00"}}); err != nil {
		t.Fatal(err)
	}
	if n, err := s.SendDueReminders(ctx); err != nil || n < 1 {
		t.Fatalf("child reminder %d %v", n, err)
	}
	if title := one[string](t, `SELECT title FROM notifications WHERE user_id = $1 AND kind = 'reminder'`, mum.user); title != "Visit reminder for Tobi" {
		t.Fatalf("child reminder title %q", title)
	}
	m, err := s.UpdateChild(ctx, mum.user, child, ChildPatch{BloodGroup: ptr("O+")})
	if err != nil || m == nil || *m.BloodGroup != "O+" {
		t.Fatalf("update child: %+v %v", m, err)
	}
	wantCode(t, s.RemoveMember(ctx, mum.user, child), "child_needs_support")

	// An adult: invited by SMS, says yes, can take it back.
	_, err = s.AddMember(ctx, mum.user, MemberInput{Relation: "parent", FullName: "Grace Bello", Phone: &mum.phone})
	wantCode(t, err, "own_phone")
	local := "0" + strings.TrimPrefix(gran.phone, "+234")
	inv, err := s.AddMember(ctx, mum.user, MemberInput{Relation: "parent", FullName: "Grace Bello", Phone: &local})
	if err != nil || inv.Invite == nil || inv.Invite.Phone != gran.phone {
		t.Fatalf("invite: %+v %v", inv, err)
	}
	if got := sms.sent[gran.phone]; len(got) != 1 || !strings.Contains(got[0], "Funmi Bello asked") {
		t.Fatalf("invite sms %q", got)
	}
	_, err = s.AddMember(ctx, mum.user, MemberInput{Relation: "parent", FullName: "Grace Bello", Phone: &local})
	wantCode(t, err, "invite_pending")
	wantCode(t, s.AcceptInvite(ctx, mum.user, inv.Invite.ID), "invite_not_found") // not her phone

	f, err := s.Family(ctx, gran.user)
	if err != nil || len(f.Received) != 1 || f.Received[0].From != "Funmi Bello" || f.Received[0].Phone != "" {
		t.Fatalf("gran family: %+v %v", f, err)
	}
	_, err = s.Chart(ctx, mum.user, gran.patient)
	wantCode(t, err, "patient_not_found")
	if err := s.AcceptInvite(ctx, gran.user, inv.Invite.ID); err != nil {
		t.Fatal(err)
	}
	if _, err := s.Chart(ctx, mum.user, gran.patient); err != nil {
		t.Fatalf("mum sees gran: %v", err)
	}
	f, _ = s.Family(ctx, mum.user)
	if len(f.Members) != 2 || len(f.Sent) != 0 {
		t.Fatalf("mum family: %+v", f)
	}
	f, _ = s.Family(ctx, gran.user)
	if len(f.Carers) != 1 || f.Carers[0].GuardianID != mum.patient {
		t.Fatalf("gran carers: %+v", f.Carers)
	}
	_, err = s.UpdateChild(ctx, mum.user, gran.patient, ChildPatch{BloodGroup: ptr("A+")})
	wantCode(t, err, "member_not_found")
	if err := s.RevokeCarer(ctx, gran.user, mum.patient); err != nil {
		t.Fatal(err)
	}
	_, err = s.Chart(ctx, mum.user, gran.patient)
	wantCode(t, err, "patient_not_found")

	// Expired requests can't be accepted.
	again, err := s.AddMember(ctx, mum.user, MemberInput{Relation: "parent", FullName: "Grace Bello", Phone: &local})
	if err != nil {
		t.Fatal(err)
	}
	s.now = func() time.Time { return now.Add(8 * 24 * time.Hour) }
	wantCode(t, s.AcceptInvite(ctx, gran.user, again.Invite.ID), "invite_expired")
	if err := s.DeclineInvite(ctx, gran.user, again.Invite.ID); err != nil {
		t.Fatal(err)
	}
}

func TestSettings(t *testing.T) {
	s, _ := setup(t)
	ctx := context.Background()
	p := mkPatient(t, "Ayo Bello")
	got, err := s.Settings(ctx, p.user)
	if err != nil || len(got) != 0 {
		t.Fatalf("empty: %v %v", got, err)
	}
	_, err = s.SetSettings(ctx, p.user, map[string]json.RawMessage{"theme": json.RawMessage(`"dark"`)})
	wantCode(t, err, "bad_settings")
	if _, err := s.SetSettings(ctx, p.user, map[string]json.RawMessage{
		"display": json.RawMessage(`{"text_size":"large"}`), "data_saver": json.RawMessage(`true`)}); err != nil {
		t.Fatal(err)
	}
	got, err = s.SetSettings(ctx, p.user, map[string]json.RawMessage{"data_saver": json.RawMessage(`null`)})
	if err != nil || len(got) != 1 || string(got["display"]) != `{"text_size": "large"}` {
		t.Fatalf("merged: %s %v", got["display"], err)
	}
	huge := json.RawMessage(`"` + strings.Repeat("x", 5000) + `"`)
	_, err = s.SetSettings(ctx, p.user, map[string]json.RawMessage{"privacy": huge})
	wantCode(t, err, "settings_too_big")
}

func ptr[T any](v T) *T { return &v }
