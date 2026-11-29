package admin

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func TestDoctorAccounts(t *testing.T) {
	s, c := setup(t)
	ctx := context.Background()
	a := newAdmin(t, "Funke Adebayo", true)
	w := newWorld(t, c.now())
	exec(t, `UPDATE consults SET status = 'completed' WHERE id = $1`, w.consult)
	exec(t, `UPDATE doctors SET rating_sum = 9, rating_count = 2, online = true WHERE user_id = $1`, w.doctor)
	soon := c.now().Add(48 * time.Hour)
	exec(t, `INSERT INTO consults (patient_id, doctor_id, booked_by, mode, status, during, reason, price_kobo)
		VALUES ($1, $2, $3, 'audio', 'booked', tstzrange($4, $5), 'Follow-up', 2500000)`,
		w.patient, w.doctor, w.patientUser, soon, soon.Add(20*time.Minute))
	newSession(t, w.doctor)

	list, err := s.Doctors(ctx, "", "Kemi Adeyemi")
	if err != nil {
		t.Fatal(err)
	}
	var found *DoctorRow
	for _, d := range list {
		if d.ID == w.doctor {
			found = d
		}
	}
	if found == nil || found.Rating != 4.5 || found.Consults != 1 || found.Upcoming != 1 || found.Fee != "₦25,000" {
		t.Fatalf("directory row: %+v", found)
	}
	_, err = s.Doctors(ctx, "nope", "")
	wantCode(t, err, "bad_status")

	d, err := s.Doctor(ctx, a, w.doctor, ip)
	if err != nil {
		t.Fatal(err)
	}
	if len(d.Recent) != 2 || d.Recent[0].Mode != "audio" || d.Status != "approved" {
		t.Fatalf("detail: %+v", d)
	}
	if n := one[int](t, `SELECT count(*) FROM access_log WHERE record_id = $1 AND area = 'account' AND action = 'view'`, w.doctor); n != 1 {
		t.Fatalf("view not logged: %d", n)
	}

	_, err = s.SuspendDoctor(ctx, a, w.doctor, " ", ip)
	wantCode(t, err, "reason_required")
	out, err := s.SuspendDoctor(ctx, a, w.doctor, "Licence lapsed", ip)
	if err != nil {
		t.Fatal(err)
	}
	if out.Doctor.Status != "suspended" || out.Upcoming != 1 || out.Doctor.Online ||
		out.Doctor.SuspendedReason == nil || *out.Doctor.SuspendedReason != "Licence lapsed" {
		t.Fatalf("suspend: %+v", out.Doctor)
	}
	if one[string](t, `SELECT status::text FROM users WHERE id = $1`, w.doctor) != "suspended" || openSessions(t, w.doctor) != 0 {
		t.Fatal("doctor still able to sign in")
	}
	_, err = s.SuspendDoctor(ctx, a, w.doctor, "Again", ip)
	wantCode(t, err, "not_approved")

	out, err = s.ReinstateDoctor(ctx, a, w.doctor, "Licence renewed", ip)
	if err != nil {
		t.Fatal(err)
	}
	if out.Doctor.Status != "approved" || out.Doctor.SuspendedReason != nil ||
		one[string](t, `SELECT status::text FROM users WHERE id = $1`, w.doctor) != "active" {
		t.Fatalf("reinstate: %+v", out.Doctor)
	}
	_, err = s.ReinstateDoctor(ctx, a, w.doctor, "", ip)
	wantCode(t, err, "not_suspended")
	if n := one[int](t, `SELECT count(*) FROM access_log WHERE record_id = $1 AND area = 'account' AND action = 'change'`, w.doctor); n != 2 {
		t.Fatalf("changes logged: %d", n)
	}
	_, err = s.Doctor(ctx, a, "not-a-uuid", ip)
	wantCode(t, err, "not_found")
}

func TestPatientAccounts(t *testing.T) {
	s, c := setup(t)
	ctx := context.Background()
	a := newAdmin(t, "Funke Adebayo", true)
	w := newWorld(t, c.now())
	pay(t, w, 2500000)
	exec(t, `UPDATE patients SET date_of_birth = $2, sex = 'male' WHERE id = $1`, w.patient, c.now().AddDate(-34, 0, -3))
	exec(t, `UPDATE users SET email = $2 WHERE id = $1`, w.patientUser, "chidi"+digits(6)+"@example.com")
	child := one[string](t, `INSERT INTO patients (navid_id, full_name) VALUES ($1, 'Ada Nnamdi') RETURNING id`, "NV-T"+digits(8))
	exec(t, `INSERT INTO patient_guardians (patient_id, guardian_id, relation, consent_method) VALUES ($1, $2, 'Child', 'guardian')`, child, w.patient)
	newSession(t, w.patientUser)
	newSession(t, w.patientUser)

	_, err := s.Patients(ctx, "a")
	wantCode(t, err, "search_required")
	phone := one[string](t, `SELECT phone FROM users WHERE id = $1`, w.patientUser)
	for _, q := range []string{w.navid, phone, "0" + phone[4:], "Chidi Nn"} {
		list, err := s.Patients(ctx, q)
		if err != nil {
			t.Fatal(err)
		}
		hit := false
		for _, p := range list {
			if p.ID == w.patient {
				hit = true
				if p.Age == nil || *p.Age != 34 || p.Status != "active" || !p.Login || p.Consults != 1 {
					t.Fatalf("row: %+v", p)
				}
				if p.Phone == phone || p.Email[1:4] != "•" {
					t.Fatalf("not masked: %+v", p)
				}
			}
		}
		if !hit {
			t.Fatalf("search %q missed the patient", q)
		}
	}
	if list, _ := s.Patients(ctx, "%"); len(list) != 0 {
		t.Fatalf("%% matched everyone: %d", len(list))
	}

	p, err := s.Patient(ctx, a, w.patient, ip)
	if err != nil {
		t.Fatal(err)
	}
	if p.Devices != 2 || len(p.Family) != 1 || p.Family[0].Kind != "dependent" ||
		len(p.Recent) != 1 || p.Recent[0].Paid != "paid" || p.Recent[0].With != "Dr. Kemi Adeyemi" {
		t.Fatalf("detail: %+v", p)
	}
	// The patient sees the admin looked, in their privacy page.
	if n := one[int](t, `SELECT count(*) FROM access_log WHERE patient_id = $1 AND area = 'account'`, w.patient); n != 1 {
		t.Fatalf("view not logged: %d", n)
	}

	p, err = s.SignOutPatient(ctx, a, w.patient, ip)
	if err != nil || p.Devices != 0 {
		t.Fatalf("sign out: %v %+v", err, p)
	}
	_, err = s.SuspendPatient(ctx, a, w.patient, "", ip)
	wantCode(t, err, "reason_required")
	p, err = s.SuspendPatient(ctx, a, w.patient, "Abusive to doctors", ip)
	if err != nil || p.Status != "suspended" || p.SuspendedReason == nil {
		t.Fatalf("suspend: %v %+v", err, p)
	}
	_, err = s.SuspendPatient(ctx, a, w.patient, "Again", ip)
	wantCode(t, err, "not_active")
	p, err = s.ReactivatePatient(ctx, a, w.patient, "Apologised", ip)
	if err != nil || p.Status != "active" || p.SuspendedReason != nil {
		t.Fatalf("reactivate: %v %+v", err, p)
	}

	_, err = s.SuspendPatient(ctx, a, child, "No login", ip)
	wantCode(t, err, "no_login")
	cp, err := s.Patient(ctx, a, child, ip)
	if err != nil || cp.Status != "no_login" || len(cp.Family) != 1 || cp.Family[0].Kind != "guardian" {
		t.Fatalf("child: %v %+v", err, cp)
	}
}

func TestAccountPermissions(t *testing.T) {
	for _, tc := range []struct {
		role, perm string
		ok         bool
	}{
		{"support", PermPatients, true},
		{"medical", PermPatients, true},
		{"finance", PermPatients, false},
		{"support", PermDoctors, false},
	} {
		h := need(tc.perm)(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(204) }))
		r := httptest.NewRequest("GET", "/", nil)
		r = r.WithContext(context.WithValue(r.Context(), roleKey{}, tc.role))
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, r)
		if (rec.Code == 204) != tc.ok {
			t.Fatalf("%s %s: got %d", tc.role, tc.perm, rec.Code)
		}
	}
}
