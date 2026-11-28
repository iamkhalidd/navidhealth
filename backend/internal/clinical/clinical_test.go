package clinical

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

// These need a real Postgres: set TEST_DATABASE_URL. Each test makes its own
// people and consults, so they can share a database.

var (
	poolOnce sync.Once
	pool     *pgxpool.Pool
	poolErr  error
	ip       = netip.MustParseAddr("10.0.0.1")
)

type fakeSMS struct {
	mu   sync.Mutex
	sent []string
}

func (f *fakeSMS) Send(_ context.Context, phone, text string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.sent = append(f.sent, phone+": "+text)
	return nil
}

func (f *fakeSMS) wait(t *testing.T, n int) []string {
	t.Helper()
	for range 100 {
		f.mu.Lock()
		if len(f.sent) >= n {
			out := append([]string(nil), f.sent...)
			f.mu.Unlock()
			return out
		}
		f.mu.Unlock()
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatalf("want %d SMS, got %v", n, f.sent)
	return nil
}

var now = time.Date(2026, 11, 30, 9, 0, 0, 0, time.UTC)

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

func exec(t *testing.T, sql string, args ...any) {
	t.Helper()
	if _, err := pool.Exec(context.Background(), sql, args...); err != nil {
		t.Fatal(err)
	}
}

func one[T any](t *testing.T, sql string, args ...any) T {
	t.Helper()
	var v T
	if err := pool.QueryRow(context.Background(), sql, args...).Scan(&v); err != nil {
		t.Fatal(err)
	}
	return v
}

type world struct {
	doctor, user, patient, consult string
}

// newWorld makes a doctor, a patient and a consult in the given status.
func newWorld(t *testing.T, status string, dob *time.Time) world {
	t.Helper()
	var w world
	w.doctor = one[string](t, `INSERT INTO users (role, phone, password_hash) VALUES ('doctor', $1, 'test-only') RETURNING id`, "+23482"+digits(8))
	exec(t, `INSERT INTO doctors (user_id, folio_number, full_name, specialty, fee_kobo, status, approved_at)
		VALUES ($1, $2, 'Ada Test', 'General practice', 1500000, 'approved', now())`, w.doctor, "MDCN/T"+digits(8))
	w.user = one[string](t, `INSERT INTO users (role, phone) VALUES ('patient', $1) RETURNING id`, "+23481"+digits(8))
	w.patient = one[string](t, `INSERT INTO patients (user_id, navid_id, full_name, date_of_birth) VALUES ($1, $2, 'Ayo Bello', $3) RETURNING id`,
		w.user, "NV-T"+digits(8), dob)
	start := now.Add(-30 * time.Minute) // each world has its own doctor, so no overlap
	w.consult = one[string](t, `INSERT INTO consults (patient_id, doctor_id, booked_by, mode, status, during, reason, price_kobo)
		VALUES ($1, $2, $3, 'video', $4, tstzrange($5, $6), 'Fever', 1500000) RETURNING id`,
		w.patient, w.doctor, w.user, status, start, start.Add(20*time.Minute))
	return w
}

func drug(t *testing.T, name string) string {
	return one[string](t, `SELECT id::text FROM drugs WHERE name = $1`, name)
}

func wantCode(t *testing.T, err error, code string) *httpx.Error {
	t.Helper()
	var he *httpx.Error
	if !errors.As(err, &he) || he.Code != code {
		t.Fatalf("want error %q, got %v", code, err)
	}
	return he
}

func kinds(ic ItemCheck) string {
	var k []string
	for _, is := range ic.Issues {
		k = append(k, is.Kind+":"+is.Severity)
	}
	return strings.Join(k, ",")
}

func TestNotes(t *testing.T) {
	s, _ := setup(t)
	ctx := context.Background()
	w := newWorld(t, "booked", nil)

	if _, err := s.GetNote(ctx, w.doctor, w.consult, ip); err == nil {
		t.Fatal("note before the call started")
	}
	exec(t, `UPDATE consults SET status = 'in_progress' WHERE id = $1`, w.consult)

	other := newWorld(t, "in_progress", nil)
	wantCode(t, func() error { _, err := s.GetNote(ctx, other.doctor, w.consult, ip); return err }(), "not_found")

	n, err := s.GetNote(ctx, w.doctor, w.consult, ip)
	if err != nil || n.UpdatedAt != nil || n.Signed {
		t.Fatalf("blank note: %+v %v", n, err)
	}
	_, err = s.SaveNote(ctx, w.doctor, w.consult, NoteInput{ICD10: []string{"nonsense"}}, ip)
	wantCode(t, err, "bad_icd10")

	n, err = s.SaveNote(ctx, w.doctor, w.consult, NoteInput{
		Subjective: "Fever for 2 days", Assessment: "Likely malaria", ICD10: []string{"b54", "B54"}, AIUsed: true,
	}, ip)
	if err != nil || len(n.ICD10) != 1 || n.ICD10[0] != "B54" || !n.AIUsed {
		t.Fatalf("save: %+v %v", n, err)
	}
	// Signing needs the call ended and a plan.
	_, err = s.SignNote(ctx, w.doctor, w.consult, ip)
	wantCode(t, err, "call_not_ended")
	exec(t, `UPDATE consults SET status = 'note_to_sign' WHERE id = $1`, w.consult)
	_, err = s.SignNote(ctx, w.doctor, w.consult, ip)
	wantCode(t, err, "note_incomplete")

	// The patient can't read anything yet.
	_, err = s.VisitSummary(ctx, w.user, w.consult)
	wantCode(t, err, "summary_not_ready")

	if _, err = s.SaveNote(ctx, w.doctor, w.consult, NoteInput{
		Subjective: "Fever for 2 days", Assessment: "Likely malaria", Plan: "ACT for 3 days", ICD10: []string{"B54"},
		Advice: []string{"Drink plenty of water", " "}, WarningSigns: "Confusion or fits: go to hospital",
	}, ip); err != nil {
		t.Fatal(err)
	}
	hist, err := s.NoteHistory(ctx, w.doctor, w.consult)
	if err != nil || len(hist) != 6 { // subjective, assessment, icd10 · plan, advice, warning signs
		t.Fatalf("history: %d %v", len(hist), err)
	}

	n, err = s.SignNote(ctx, w.doctor, w.consult, ip)
	if err != nil || !n.Signed {
		t.Fatalf("sign: %+v %v", n, err)
	}
	if st := one[string](t, `SELECT status::text FROM consults WHERE id = $1`, w.consult); st != "completed" {
		t.Fatalf("status %s", st)
	}
	_, err = s.SaveNote(ctx, w.doctor, w.consult, NoteInput{Plan: "changed"}, ip)
	wantCode(t, err, "note_signed")
	_, err = s.SignNote(ctx, w.doctor, w.consult, ip)
	wantCode(t, err, "note_signed")

	msgs := queuedSMS(t, w.user)
	if !strings.Contains(msgs[0], "signed your visit summary") || strings.Contains(msgs[0], "malaria") {
		t.Fatalf("sms: %v", msgs)
	}

	sum, err := s.VisitSummary(ctx, w.user, w.consult)
	if err != nil || sum.Plan != "ACT for 3 days" || len(sum.Advice) != 1 || sum.Doctor != "Dr. Ada Test" {
		t.Fatalf("summary: %+v %v", sum, err)
	}
	// Someone else's account can't.
	_, err = s.VisitSummary(ctx, other.user, w.consult)
	wantCode(t, err, "not_found")

	if got := one[int](t, `SELECT count(*) FROM access_log WHERE record_id = $1 AND actor_id = $2`, w.consult, w.doctor); got < 3 {
		t.Fatalf("access log rows %d", got)
	}
}

func TestPrescriptionChecks(t *testing.T) {
	s, _ := setup(t)
	ctx := context.Background()
	w := newWorld(t, "in_progress", nil)
	exec(t, `INSERT INTO allergies (patient_id, substance, drug_group) VALUES ($1, 'Penicillin', 'penicillin')`, w.patient)

	item := func(name string, dose, times int) RxItem {
		return RxItem{DrugID: drug(t, name), DoseMg: dose, TimesPerDay: times, DurationDays: 5, Quantity: "1 pack"}
	}

	// Allergy: a stop.
	c, err := s.CheckPrescription(ctx, w.doctor, w.consult, []RxItem{item("Amoxicillin", 500, 3)})
	if err != nil || !c.Blocked || c.CanSign || kinds(c.Items[0]) != "allergy:stop" {
		t.Fatalf("allergy: %+v %v", c, err)
	}
	// Two NSAIDs that mustn't go together: a stop on the second only.
	c, _ = s.CheckPrescription(ctx, w.doctor, w.consult, []RxItem{item("Ibuprofen", 400, 3), item("Diclofenac", 50, 2)})
	if !c.Blocked || len(c.Items[0].Issues) != 0 || kinds(c.Items[1]) != "interaction:stop" {
		t.Fatalf("nsaids: %s | %s", kinds(c.Items[0]), kinds(c.Items[1]))
	}
	// Same drug twice.
	c, _ = s.CheckPrescription(ctx, w.doctor, w.consult, []RxItem{item("Paracetamol", 500, 3), item("Paracetamol", 1000, 2)})
	if !c.Blocked || kinds(c.Items[1]) != "duplicate:stop" {
		t.Fatalf("duplicate: %s", kinds(c.Items[1]))
	}
	// Warnings: over the daily max and an odd strength; then controlled.
	c, _ = s.CheckPrescription(ctx, w.doctor, w.consult, []RxItem{item("Paracetamol", 1300, 4), item("Tramadol", 50, 2)})
	if c.Blocked || !c.NeedsReason || kinds(c.Items[0]) != "max_dose:warn,strength:warn" || kinds(c.Items[1]) != "controlled:warn" {
		t.Fatalf("warnings: %s | %s", kinds(c.Items[0]), kinds(c.Items[1]))
	}
	// Not in the list.
	c, _ = s.CheckPrescription(ctx, w.doctor, w.consult, []RxItem{{DrugName: "Herbal mix", DoseMg: 5, TimesPerDay: 1, DurationDays: 3, Quantity: "1 bottle"}})
	if kinds(c.Items[0]) != "unlisted:warn" {
		t.Fatalf("unlisted: %s", kinds(c.Items[0]))
	}
	_, err = s.CheckPrescription(ctx, w.doctor, w.consult, []RxItem{{DrugID: drug(t, "Paracetamol"), DoseMg: 500}})
	wantCode(t, err, "bad_item")
	_, err = s.CheckPrescription(ctx, w.doctor, w.consult, nil)
	wantCode(t, err, "bad_items")

	// Signing: blocked and missing-reason both refuse, with the checks attached.
	_, err = s.SignPrescription(ctx, w.doctor, w.consult, []RxItem{item("Amoxicillin", 500, 3)}, ip)
	if he := wantCode(t, err, "rx_blocked"); he.Details == nil {
		t.Fatal("no details on rx_blocked")
	}
	warfarin := item("Warfarin", 5, 1)
	_, err = s.SignPrescription(ctx, w.doctor, w.consult, []RxItem{warfarin}, ip)
	if err != nil {
		t.Fatalf("warfarin: %v", err)
	}
	// A new NSAID now meets the current warfarin prescription.
	ibu := item("Ibuprofen", 400, 3)
	c, _ = s.CheckPrescription(ctx, w.doctor, w.consult, []RxItem{ibu})
	if kinds(c.Items[0]) != "interaction:warn" || !strings.Contains(c.Items[0].Issues[0].Message, "current prescription") {
		t.Fatalf("current interaction: %+v", c.Items[0])
	}
	_, err = s.SignPrescription(ctx, w.doctor, w.consult, []RxItem{ibu}, ip)
	wantCode(t, err, "reason_needed")
	ibu.OverrideReason = "Short course, INR checked last week"
	p, err := s.SignPrescription(ctx, w.doctor, w.consult, []RxItem{ibu, item("Paracetamol", 1000, 4)}, ip)
	if err != nil || len(p.Items) != 2 || p.Items[0].DrugName != "Ibuprofen" || p.Items[1].DrugName != "Paracetamol" {
		t.Fatalf("sign: %+v %v", p, err)
	}
	if p.Items[0].OverrideReason == nil || p.Items[1].OverrideReason != nil {
		t.Fatalf("reasons: %+v", p.Items)
	}
	if p.Items[0].Dose != "400 mg" || p.Items[0].Frequency != "3 times a day" || p.Items[1].Instructions == nil {
		t.Fatalf("item text: %+v", p.Items)
	}
	if NormalizeCode(strings.ToLower(strings.ReplaceAll(p.Code, "-", " "))) != p.Code {
		t.Fatalf("code %s doesn't normalize", p.Code)
	}

	// The patient sees both, without the doctor's reasons.
	mine, err := s.MyPrescriptions(ctx, w.user, "")
	if err != nil || len(mine) != 2 || mine[0].Items[0].OverrideReason != nil {
		t.Fatalf("mine: %d %v", len(mine), err)
	}
	other := newWorld(t, "in_progress", nil)
	if list, _ := s.MyPrescriptions(ctx, other.user, ""); len(list) != 0 {
		t.Fatal("another account sees prescriptions")
	}
	_, err = s.MyPrescriptions(ctx, w.user, other.patient)
	if list, _ := s.MyPrescriptions(ctx, w.user, other.patient); err != nil || len(list) != 0 {
		t.Fatal("filter by someone else's patient leaked")
	}

	// After the note is signed, no more prescriptions.
	exec(t, `UPDATE consults SET status = 'completed' WHERE id = $1`, w.consult)
	_, err = s.SignPrescription(ctx, w.doctor, w.consult, []RxItem{item("Loratadine", 10, 1)}, ip)
	wantCode(t, err, "rx_closed")
}

func TestChildWarning(t *testing.T) {
	s, _ := setup(t)
	dob := now.AddDate(-7, 0, 0)
	w := newWorld(t, "in_progress", &dob)
	c, err := s.CheckPrescription(context.Background(), w.doctor, w.consult, []RxItem{
		{DrugID: drug(t, "Paracetamol"), DoseMg: 500, TimesPerDay: 3, DurationDays: 3, Quantity: "9 tablets"}})
	if err != nil || kinds(c.Items[0]) != "child:warn" {
		t.Fatalf("child: %+v %v", c, err)
	}
}

func TestPharmacy(t *testing.T) {
	s, _ := setup(t)
	ctx := context.Background()
	w := newWorld(t, "in_progress", nil)
	p, err := s.SignPrescription(ctx, w.doctor, w.consult, []RxItem{
		{DrugID: drug(t, "Amoxicillin"), DoseMg: 500, TimesPerDay: 3, DurationDays: 7, Quantity: "21 capsules"}}, ip)
	if err != nil {
		t.Fatal(err)
	}

	pharmacist := one[string](t, `INSERT INTO users (role, email, password_hash) VALUES ('pharmacist', $1, 'test-only') RETURNING id`,
		"ph"+digits(8)+"@example.test")
	_, err = s.CheckCode(ctx, pharmacist, p.Code, ip)
	wantCode(t, err, "not_a_pharmacy")

	shop := one[string](t, `INSERT INTO partners (type, name, area, status, received)
		VALUES ('pharmacy', 'Test Pharmacy', 'Yaba', 'active', '{licence,superintendent,payout,test_scan}') RETURNING id`)
	exec(t, `INSERT INTO partner_staff (partner_id, user_id) VALUES ($1, $2)`, shop, pharmacist)

	_, err = s.CheckCode(ctx, pharmacist, "RX-0000-0000", ip)
	wantCode(t, err, "rx_not_found")
	v, err := s.CheckCode(ctx, pharmacist, strings.ToLower(p.Code), ip)
	if err != nil || v.Status != "valid" || v.PatientName != "Ayo Bello" || len(v.Items) != 1 || v.Folio == "" {
		t.Fatalf("check: %+v %v", v, err)
	}

	v, err = s.Dispense(ctx, pharmacist, p.Code, ip)
	if err != nil || v.Status != "used" || !v.UsedHere {
		t.Fatalf("dispense: %+v %v", v, err)
	}
	_, err = s.Dispense(ctx, pharmacist, p.Code, ip)
	wantCode(t, err, "rx_used")
	if msgs := queuedSMS(t, w.user); !strings.Contains(msgs[0], "Test Pharmacy") {
		t.Fatalf("sms: %v", msgs)
	}
	if got := one[int](t, `SELECT count(*) FROM access_log WHERE actor_id = $1 AND area = 'partner'`, pharmacist); got != 2 { // view + dispense; refusals roll back
		t.Fatalf("partner access rows %d", got)
	}

	// An expired one.
	p2, err := s.SignPrescription(ctx, w.doctor, w.consult, []RxItem{
		{DrugID: drug(t, "Loratadine"), DoseMg: 10, TimesPerDay: 1, DurationDays: 5, Quantity: "5 tablets"}}, ip)
	if err != nil {
		t.Fatal(err)
	}
	exec(t, `UPDATE prescriptions SET valid_until = $2 WHERE id = $1`, p2.ID, now.Add(-time.Minute))
	_, err = s.Dispense(ctx, pharmacist, p2.Code, ip)
	wantCode(t, err, "rx_expired")
	if n, err := s.ExpirePrescriptions(ctx); err != nil || n < 1 {
		t.Fatalf("expire: %d %v", n, err)
	}
	if st := one[string](t, `SELECT status::text FROM prescriptions WHERE id = $1`, p2.ID); st != "expired" {
		t.Fatalf("status %s", st)
	}
}

func TestEscalation(t *testing.T) {
	s, _ := setup(t)
	ctx := context.Background()
	w := newWorld(t, "in_progress", nil)
	fac := one[string](t, `INSERT INTO facilities (name, detail, phone, area) VALUES ('LUTH', 'Idi-Araba, Surulere', '+2340000000', 'Surulere') RETURNING id`)

	_, err := s.Escalate(ctx, w.doctor, w.consult, EscalateInput{Urgency: "soon", Reasons: []string{"x"}}, ip)
	wantCode(t, err, "bad_urgency")
	_, err = s.Escalate(ctx, w.doctor, w.consult, EscalateInput{Urgency: "now"}, ip)
	wantCode(t, err, "reasons_needed")

	es, err := s.Escalate(ctx, w.doctor, w.consult, EscalateInput{
		Urgency: "now", Reasons: []string{"Chest pain"}, Note: "Suspected ACS", FacilityID: fac, SendSummary: true, StayOnCall: true}, ip)
	if err != nil || es.Facility == nil || es.Facility.Name != "LUTH" {
		t.Fatalf("escalate: %+v %v", es, err)
	}
	msgs := queuedSMS(t, w.user)
	if !strings.Contains(msgs[0], "emergency department") || !strings.Contains(msgs[0], "LUTH") || strings.Contains(msgs[0], "Chest") {
		t.Fatalf("sms: %v", msgs)
	}

	// The summary shows it, without the doctor's note.
	exec(t, `UPDATE consults SET status = 'note_to_sign' WHERE id = $1`, w.consult)
	if _, err := s.SaveNote(ctx, w.doctor, w.consult, NoteInput{Assessment: "Chest pain", Plan: "Sent to ED"}, ip); err != nil {
		t.Fatal(err)
	}
	if _, err := s.SignNote(ctx, w.doctor, w.consult, ip); err != nil {
		t.Fatal(err)
	}
	sum, err := s.VisitSummary(ctx, w.user, w.consult)
	if err != nil || sum.Escalation == nil || sum.Escalation.Urgency != "now" || sum.Escalation.Note != "" {
		t.Fatalf("summary escalation: %+v %v", sum, err)
	}
	_, err = s.Escalate(ctx, w.doctor, w.consult, EscalateInput{Urgency: "now", Reasons: []string{"x"}}, ip)
	wantCode(t, err, "escalate_closed")
}

func TestNormalizeCode(t *testing.T) {
	for in, want := range map[string]string{
		"RX-7KQ2-M9PD": "RX-7KQ2-M9PD", "rx 7kq2 m9pd": "RX-7KQ2-M9PD", "7KQ2M9PD": "RX-7KQ2-M9PD",
		"RX-7KQ0-M9PD": "", "RX-7KQ": "", "": "",
	} {
		if got := NormalizeCode(in); got != want {
			t.Errorf("%q: got %q want %q", in, got, want)
		}
	}
	for range 50 {
		if c := newCode(); NormalizeCode(c) != c {
			t.Fatalf("bad code %s", c)
		}
	}
}

// queuedSMS is the SMS text queued for a user through notify, newest first.
func queuedSMS(t *testing.T, user string) []string {
	t.Helper()
	rows, err := pool.Query(context.Background(), `
		SELECT n.data->>'_sms' FROM notifications n JOIN notification_deliveries d ON d.notification_id = n.id AND d.channel = 'sms'
		WHERE n.user_id = $1 ORDER BY n.created_at DESC, d.id DESC`, user)
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	var out []string
	for rows.Next() {
		var v *string
		if err := rows.Scan(&v); err != nil {
			t.Fatal(err)
		}
		if v != nil {
			out = append(out, *v)
		}
	}
	if len(out) == 0 {
		t.Fatalf("no SMS queued for %s", user)
	}
	return out
}
