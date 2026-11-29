package admin

import (
	"bytes"
	"context"
	"strings"
	"testing"
	"time"
)

func TestConsultsAndCancel(t *testing.T) {
	s, c := setup(t)
	ctx := context.Background()
	a := newAdmin(t, "Tolu Bello", true)
	w := newWorld(t, c.now())
	past := pay(t, w, 2500000)

	soon := c.now().Add(30 * time.Hour)
	next := w
	next.consult = one[string](t, `INSERT INTO consults (patient_id, doctor_id, booked_by, mode, status, during, reason, price_kobo)
		VALUES ($1, $2, $3, 'audio', 'booked', tstzrange($4, $5), 'Secret reason', 1500000) RETURNING id`,
		w.patient, w.doctor, w.patientUser, soon, soon.Add(20*time.Minute))
	pay(t, next, 1500000)

	up, err := s.Consults(ctx, ConsultFilter{Q: w.navid})
	if err != nil {
		t.Fatal(err)
	}
	if len(up) != 1 || up[0].ID != next.consult || up[0].Paid != "₦15,000" || up[0].Payment != "paid" || up[0].Patient != "Chidi Nnamdi" {
		t.Fatalf("upcoming: %+v", up)
	}
	done, err := s.Consults(ctx, ConsultFilter{View: "past", PatientID: w.patient})
	if err != nil || len(done) != 1 || done[0].ID != w.consult {
		t.Fatalf("past: %v %+v", err, done)
	}
	_, err = s.Consults(ctx, ConsultFilter{View: "soon"})
	wantCode(t, err, "bad_view")

	d, err := s.Consult(ctx, a, next.consult, ip)
	if err != nil {
		t.Fatal(err)
	}
	if !d.CanCancel || d.RefundableKobo != 1500000 || len(d.Payments) != 1 {
		t.Fatalf("detail: %+v", d)
	}
	if n := one[int](t, `SELECT count(*) FROM access_log WHERE record_id = $1 AND area = 'consult' AND action = 'view'`, next.consult); n != 1 {
		t.Fatalf("view not logged: %d", n)
	}

	_, err = s.CancelConsult(ctx, a, "medical", next.consult, "Doctor unwell", true, ip)
	if err != errForbidden {
		t.Fatalf("medical refund: %v", err)
	}
	_, err = s.CancelConsult(ctx, a, "support", next.consult, " ", true, ip)
	wantCode(t, err, "reason_required")
	_, err = s.CancelConsult(ctx, a, "support", w.consult, "Too late", false, ip)
	wantCode(t, err, "not_cancellable")

	out, err := s.CancelConsult(ctx, a, "support", next.consult, "Doctor unwell", true, ip)
	if err != nil {
		t.Fatal(err)
	}
	if out.Status != "cancelled" || out.CanCancel || out.RefundableKobo != 0 || len(out.Refunds) != 1 ||
		out.Refunds[0].Status != "approved" || out.Refunds[0].AmountKobo != 1500000 {
		t.Fatalf("cancel: %+v", out)
	}
	if n := one[int](t, `SELECT count(*) FROM notifications WHERE user_id IN ($1, $2) AND dedupe_key = $3`,
		w.patientUser, w.doctor, "admin-cancel:"+next.consult); n != 2 {
		t.Fatalf("notices: %d", n)
	}
	if n := one[int](t, `SELECT count(*) FROM notifications WHERE dedupe_key = $1 AND body ILIKE '%Secret%'`, "admin-cancel:"+next.consult); n != 0 {
		t.Fatal("reason for visit leaked into a notice")
	}
	_, err = s.CancelConsult(ctx, a, "support", next.consult, "Again", true, ip)
	wantCode(t, err, "not_cancellable")
	gone, err := s.Consults(ctx, ConsultFilter{View: "cancelled", Q: next.consult})
	if err != nil || len(gone) != 1 || gone[0].Refunded != "₦15,000" {
		t.Fatalf("cancelled list: %v %+v", err, gone)
	}

	// Over ₦20,000 a second admin approves.
	big := w
	later := soon.Add(24 * time.Hour)
	big.consult = one[string](t, `INSERT INTO consults (patient_id, doctor_id, booked_by, mode, status, during, reason, price_kobo)
		VALUES ($1, $2, $3, 'video', 'booked', tstzrange($4, $5), 'x', 3000000) RETURNING id`,
		w.patient, w.doctor, w.patientUser, later, later.Add(20*time.Minute))
	pay(t, big, 3000000)
	out, err = s.CancelConsult(ctx, a, "super", big.consult, "Clinic closed", true, ip)
	if err != nil || len(out.Refunds) != 1 || out.Refunds[0].Status != "awaiting_second_approval" {
		t.Fatalf("big refund: %v %+v", err, out)
	}

	// Payments: filter, totals and the export.
	list, err := s.Payments(ctx, PaymentFilter{Q: w.navid})
	if err != nil {
		t.Fatal(err)
	}
	if list.Totals.Count != 3 || list.Totals.Paid != "₦70,000" || list.Totals.RefundPending != "₦45,000" || list.Totals.Net != "₦25,000" {
		t.Fatalf("totals: %+v", list.Totals)
	}
	if list.Payments[len(list.Payments)-1].ID != past || list.Payments[0].Doctor == "" {
		t.Fatalf("order: %+v", list.Payments)
	}
	_, err = s.Payments(ctx, PaymentFilter{Status: "lost"})
	wantCode(t, err, "bad_status")
	var buf bytes.Buffer
	if err := s.PaymentsCSV(ctx, a, PaymentFilter{Q: w.navid}, ip, &buf); err != nil {
		t.Fatal(err)
	}
	if lines := strings.Count(buf.String(), "\n"); lines != 4 {
		t.Fatalf("csv lines: %d\n%s", lines, buf.String())
	}
	if n := one[int](t, `SELECT count(*) FROM access_log WHERE actor_id = $1 AND area = 'payment' AND action = 'export'`, a); n != 1 {
		t.Fatalf("export not logged: %d", n)
	}
}

func TestConsultPermissions(t *testing.T) {
	for _, c := range []struct {
		role, perm string
		want       bool
	}{
		{"support", PermConsults, true},
		{"medical", PermConsults, true},
		{"finance", PermConsults, false},
		{"finance", PermPayments, true},
		{"medical", PermPayments, false},
	} {
		if Can(c.role, c.perm) != c.want {
			t.Errorf("%s %s: want %v", c.role, c.perm, c.want)
		}
	}
}
