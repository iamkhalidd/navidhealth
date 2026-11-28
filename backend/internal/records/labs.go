package records

import (
	"context"
	"errors"
	"net/http"
	"net/netip"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/notify"
)

var (
	errNotLab      = e(http.StatusForbidden, "not_lab_staff", "Your account isn't linked to an active lab.")
	errOrderGone   = e(http.StatusNotFound, "lab_order_not_found", "No lab order matches that code at your lab. Check the code with the patient.")
	errResultGone  = e(http.StatusNotFound, "not_found", "We couldn't find that result.")
	errResultExist = e(http.StatusConflict, "result_exists", "A result was already sent for this order. Call Navid support to correct it.")
)

type LabTest struct {
	ID         string `json:"id"`
	Name       string `json:"name"`
	Sample     string `json:"sample"`
	PriceKobo  int64  `json:"price_kobo"`
	Turnaround string `json:"turnaround"`
	Fasting    bool   `json:"fasting"`
}

type Lab struct {
	ID      string  `json:"id"`
	Name    string  `json:"name"`
	Area    string  `json:"area"`
	Address *string `json:"address"`
	Phone   *string `json:"phone"`
}

func (s *Service) LabTests(ctx context.Context) ([]LabTest, error) {
	rows, err := s.db.Query(ctx, `SELECT id, name, sample, price_kobo, turnaround, fasting FROM lab_tests ORDER BY name`)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowToStructByPos[LabTest])
}

func (s *Service) Labs(ctx context.Context) ([]Lab, error) {
	rows, err := s.db.Query(ctx, `SELECT id, name, area, address, phone FROM partners
		WHERE type = 'lab' AND status = 'active' ORDER BY area, name`)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowToStructByPos[Lab])
}

// ---------- doctor orders ----------

type OrderInput struct {
	TestIDs []string `json:"test_ids"`
	LabID   string   `json:"lab_id"`
	Urgent  bool     `json:"urgent"`
	DueBy   *string  `json:"due_by"` // YYYY-MM-DD
}

type LabOrder struct {
	ID         string     `json:"id"`
	Code       string     `json:"code"`
	PatientID  string     `json:"patient_id"`
	Patient    string     `json:"patient_name"`
	ConsultID  *string    `json:"consult_id"`
	Lab        Lab        `json:"lab"`
	Tests      []LabTest  `json:"tests"`
	Urgent     bool       `json:"urgent"`
	DueBy      *string    `json:"due_by"`
	DoctorName string     `json:"doctor_name"`
	Status     string     `json:"status"` // ordered, with_doctor, ready
	CreatedAt  time.Time  `json:"created_at"`
	Result     *LabResult `json:"result,omitempty"`
}

type LabResult struct {
	ID            string     `json:"id"`
	Summary       *string    `json:"summary"`
	Abnormal      bool       `json:"abnormal"`
	Critical      bool       `json:"critical"`
	FileID        *string    `json:"file_id"`
	DoctorComment *string    `json:"doctor_comment"`
	ReceivedAt    time.Time  `json:"received_at"`
	ReleasedAt    *time.Time `json:"released_at"`
}

func (s *Service) OrderLab(ctx context.Context, doctorID, consultID string, in OrderInput, ip netip.Addr) (*LabOrder, error) {
	if !uuidRE.MatchString(consultID) {
		return nil, errNoConsult
	}
	if len(in.TestIDs) == 0 || len(in.TestIDs) > 15 {
		return nil, bad("bad_tests", "Choose between 1 and 15 tests.")
	}
	seen := map[string]bool{}
	for _, id := range in.TestIDs {
		if !uuidRE.MatchString(id) || seen[strings.ToLower(id)] {
			return nil, bad("bad_tests", "One of the tests is unknown or listed twice.")
		}
		seen[strings.ToLower(id)] = true
	}
	if !uuidRE.MatchString(in.LabID) {
		return nil, bad("bad_lab", "Choose a lab from the list.")
	}
	var due *time.Time
	if in.DueBy != nil && *in.DueBy != "" {
		d, ok := parseDate(*in.DueBy)
		today := day(s.now())
		if !ok || d.Before(today) || d.After(today.AddDate(0, 3, 0)) {
			return nil, bad("bad_due_by", "Give a due date from today up to 3 months ahead (YYYY-MM-DD).")
		}
		due = &d
	}

	var o LabOrder
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var status, bookedBy string
		err := tx.QueryRow(ctx, `SELECT c.patient_id, c.status::text, c.booked_by, d.full_name FROM consults c
			JOIN doctors d ON d.user_id = c.doctor_id WHERE c.id = $1 AND c.doctor_id = $2`, consultID, doctorID).
			Scan(&o.PatientID, &status, &bookedBy, &o.DoctorName)
		if errors.Is(err, pgx.ErrNoRows) {
			return errNoConsult
		}
		if err != nil {
			return err
		}
		if status != "in_progress" && status != "note_to_sign" && status != "completed" {
			return e(409, "consult_not_seen", "You can order tests once the visit has started.")
		}
		err = tx.QueryRow(ctx, `SELECT id, name, area, address, phone FROM partners WHERE id = $1 AND type = 'lab' AND status = 'active'`,
			in.LabID).Scan(&o.Lab.ID, &o.Lab.Name, &o.Lab.Area, &o.Lab.Address, &o.Lab.Phone)
		if errors.Is(err, pgx.ErrNoRows) {
			return bad("bad_lab", "That lab isn't taking Navid orders right now. Choose another.")
		}
		if err != nil {
			return err
		}
		rows, err := tx.Query(ctx, `SELECT id, name, sample, price_kobo, turnaround, fasting FROM lab_tests
			WHERE id = ANY($1::uuid[]) ORDER BY name`, in.TestIDs)
		if err != nil {
			return err
		}
		if o.Tests, err = pgx.CollectRows(rows, pgx.RowToStructByPos[LabTest]); err != nil {
			return err
		}
		if len(o.Tests) != len(in.TestIDs) {
			return bad("bad_tests", "One of the tests is unknown.")
		}
		var made bool
		for range 5 {
			o.Code = newCode("LAB")
			err = tx.QueryRow(ctx, `INSERT INTO lab_orders (consult_id, patient_id, doctor_id, lab_id, code, urgent, due_by, created_at)
				VALUES ($1, $2, $3, $4, $5, $6, $7, $8) ON CONFLICT (code) DO NOTHING RETURNING id, created_at`,
				consultID, o.PatientID, doctorID, o.Lab.ID, o.Code, in.Urgent, due, s.now()).Scan(&o.ID, &o.CreatedAt)
			if err == nil {
				made = true
				break
			}
			if !errors.Is(err, pgx.ErrNoRows) {
				return err
			}
		}
		if !made {
			return errors.New("records: could not pick a free lab code")
		}
		if _, err := tx.Exec(ctx, `INSERT INTO lab_order_tests (order_id, test_id) SELECT $1, unnest($2::uuid[])`, o.ID, in.TestIDs); err != nil {
			return err
		}
		if err := logAccess(ctx, tx, doctorID, "doctor", o.PatientID, "chart", "change", "lab_order", o.ID, ip); err != nil {
			return err
		}

		o.ConsultID, o.Urgent, o.Status = &consultID, in.Urgent, "ordered"
		o.DoctorName = "Dr. " + o.DoctorName
		if due != nil {
			d := due.Format("2006-01-02")
			o.DueBy = &d
		}
		users, err := careUsers(ctx, tx, o.PatientID)
		if err != nil {
			return err
		}
		// No test names in alerts: they show on the lock screen and in SMS.
		text := "Your doctor ordered a lab test. Show code " + o.Code + " at " + o.Lab.Name + ", " + o.Lab.Area + "."
		for _, u := range uniq(append(users, bookedBy)) {
			if _, err := notify.Add(ctx, tx, u, notify.Notice{
				Kind: notify.KindLab, Title: "Lab test ordered", Body: text,
				SMS:   "Navid: " + text,
				Route: "/labs/" + o.ID, Data: map[string]string{"lab_order_id": o.ID, "patient_id": o.PatientID},
				DedupeKey: "lab:" + o.ID + ":ordered",
			}); err != nil {
				return err
			}
		}
		return nil
	})
	o.CreatedAt = o.CreatedAt.UTC()
	return &o, err
}

func uniq(in []string) []string {
	seen := map[string]bool{}
	out := in[:0:0]
	for _, v := range in {
		if v != "" && !seen[v] {
			seen[v] = true
			out = append(out, v)
		}
	}
	return out
}

const orderSelect = `
	SELECT o.id, o.code, o.patient_id, pt.full_name, o.consult_id, l.id, l.name, l.area, l.address, l.phone, o.urgent,
	       to_char(o.due_by, 'YYYY-MM-DD'), d.full_name, o.created_at,
	       r.id, r.summary, r.abnormal, r.critical, r.file_id, r.doctor_comment, r.received_at, r.released_at
	FROM lab_orders o
	JOIN partners l ON l.id = o.lab_id
	JOIN doctors d ON d.user_id = o.doctor_id
	JOIN patients pt ON pt.id = o.patient_id
	LEFT JOIN lab_results r ON r.order_id = o.id`

func scanOrder(r pgx.CollectableRow) (LabOrder, error) {
	var o LabOrder
	var rid *string
	var res LabResult
	var abnormal, critical *bool
	var received *time.Time
	err := r.Scan(&o.ID, &o.Code, &o.PatientID, &o.Patient, &o.ConsultID, &o.Lab.ID, &o.Lab.Name, &o.Lab.Area, &o.Lab.Address, &o.Lab.Phone,
		&o.Urgent, &o.DueBy, &o.DoctorName, &o.CreatedAt,
		&rid, &res.Summary, &abnormal, &critical, &res.FileID, &res.DoctorComment, &received, &res.ReleasedAt)
	o.DoctorName = "Dr. " + o.DoctorName
	o.CreatedAt = o.CreatedAt.UTC()
	o.Status = "ordered"
	if rid != nil {
		res.ID, res.Abnormal, res.Critical, res.ReceivedAt = *rid, *abnormal, *critical, received.UTC()
		if res.ReleasedAt != nil {
			t := res.ReleasedAt.UTC()
			res.ReleasedAt = &t
		}
		o.Status = "with_doctor"
		if res.ReleasedAt != nil {
			o.Status = "ready"
		}
		o.Result = &res
	}
	return o, err
}

func (s *Service) withTests(ctx context.Context, q querier, orders []LabOrder) error {
	if len(orders) == 0 {
		return nil
	}
	ids := make([]string, len(orders))
	at := map[string]int{}
	for i, o := range orders {
		ids[i], at[o.ID] = o.ID, i
		orders[i].Tests = []LabTest{}
	}
	rows, err := q.Query(ctx, `SELECT ot.order_id, t.id, t.name, t.sample, t.price_kobo, t.turnaround, t.fasting
		FROM lab_order_tests ot JOIN lab_tests t ON t.id = ot.test_id WHERE ot.order_id = ANY($1::uuid[]) ORDER BY t.name`, ids)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var oid string
		var t LabTest
		if err := rows.Scan(&oid, &t.ID, &t.Name, &t.Sample, &t.PriceKobo, &t.Turnaround, &t.Fasting); err != nil {
			return err
		}
		orders[at[oid]].Tests = append(orders[at[oid]].Tests, t)
	}
	return rows.Err()
}

// PatientLabs lists a patient's orders. A result shows only once a doctor signs it.
func (s *Service) PatientLabs(ctx context.Context, userID, patientID string) ([]LabOrder, error) {
	pid, err := patientFor(ctx, s.db, userID, patientID)
	if err != nil {
		return nil, err
	}
	rows, err := s.db.Query(ctx, orderSelect+` WHERE o.patient_id = $1 ORDER BY o.created_at DESC LIMIT 100`, pid)
	if err != nil {
		return nil, err
	}
	orders, err := pgx.CollectRows(rows, scanOrder)
	if err != nil {
		return nil, err
	}
	for i := range orders {
		if orders[i].Status == "with_doctor" {
			orders[i].Result = nil // waiting for the doctor: nothing to show yet
		}
	}
	return orders, s.withTests(ctx, s.db, orders)
}

// DoctorResults lists results on the doctor's orders: to_sign (default) or signed.
func (s *Service) DoctorResults(ctx context.Context, doctorID, status string) ([]LabOrder, error) {
	cond := `r.released_at IS NULL`
	switch status {
	case "", "to_sign":
	case "signed":
		cond = `r.released_at IS NOT NULL`
	default:
		return nil, bad("bad_status", "Use to_sign or signed.")
	}
	rows, err := s.db.Query(ctx, orderSelect+` WHERE o.doctor_id = $1 AND r.id IS NOT NULL AND `+cond+`
		ORDER BY r.critical DESC, r.abnormal DESC, o.urgent DESC, r.received_at LIMIT 100`, doctorID)
	if err != nil {
		return nil, err
	}
	orders, err := pgx.CollectRows(rows, scanOrder)
	if err != nil {
		return nil, err
	}
	return orders, s.withTests(ctx, s.db, orders)
}

type SignInput struct {
	Comment  string `json:"comment"`
	Critical bool   `json:"critical"`
}

// SignResult releases a result to the patient. Critical results go out as
// urgent alerts asking the patient to talk to the doctor, with no details.
func (s *Service) SignResult(ctx context.Context, doctorID, resultID string, in SignInput, ip netip.Addr) (*LabOrder, error) {
	if !uuidRE.MatchString(resultID) {
		return nil, errResultGone
	}
	comment, ok := text(in.Comment, 0, 2000)
	if !ok {
		return nil, bad("bad_comment", "Keep the comment under 2,000 characters.")
	}
	if in.Critical && comment == "" {
		return nil, bad("comment_needed", "Add a note for the patient when you mark a result critical.")
	}
	var out LabOrder
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var orderID, patientID string
		var released *time.Time
		err := tx.QueryRow(ctx, `SELECT r.order_id, r.patient_id, r.released_at FROM lab_results r
			JOIN lab_orders o ON o.id = r.order_id WHERE r.id = $1 AND o.doctor_id = $2 FOR UPDATE OF r`, resultID, doctorID).
			Scan(&orderID, &patientID, &released)
		if errors.Is(err, pgx.ErrNoRows) {
			return errResultGone
		}
		if err != nil {
			return err
		}
		if released != nil {
			return e(409, "already_signed", "This result was already signed and sent.")
		}
		var c *string
		if comment != "" {
			c = &comment
		}
		if _, err := tx.Exec(ctx, `UPDATE lab_results SET signed_by = $2, released_at = $3, doctor_comment = $4, critical = $5
			WHERE id = $1`, resultID, doctorID, s.now(), c, in.Critical); err != nil {
			return err
		}
		if err := logAccess(ctx, tx, doctorID, "doctor", patientID, "chart", "decision", "lab_result", resultID, ip); err != nil {
			return err
		}
		rows, err := tx.Query(ctx, orderSelect+` WHERE o.id = $1`, orderID)
		if err != nil {
			return err
		}
		orders, err := pgx.CollectRows(rows, scanOrder)
		if err != nil {
			return err
		}
		if err := s.withTests(ctx, tx, orders); err != nil {
			return err
		}
		out = orders[0]

		users, err := careUsers(ctx, tx, patientID)
		if err != nil {
			return err
		}
		n := notify.Notice{
			Kind: notify.KindLab, Title: "Lab result ready",
			Body:  "Your doctor has checked your lab result. Open Navid to see it.",
			Route: "/labs/" + orderID, Data: map[string]string{"lab_order_id": orderID, "patient_id": patientID},
			DedupeKey: "lab:" + orderID + ":released",
		}
		if in.Critical {
			n.Kind, n.Title = notify.KindUrgent, "Your doctor wants to speak with you"
			n.Body = "Please open Navid now about your recent lab result. If you feel very unwell, call 112 or go to the nearest hospital."
			n.SMS = "Navid: your doctor wants to speak with you about your recent lab result. Please open the Navid app now. If you feel very unwell, call 112."
		}
		for _, u := range users {
			if _, err := notify.Add(ctx, tx, u, n); err != nil {
				return err
			}
		}
		return nil
	})
	return &out, err
}

// ---------- lab partner ----------

func labOf(ctx context.Context, q querier, userID string) (id string, err error) {
	err = q.QueryRow(ctx, `SELECT p.id FROM partner_staff s JOIN partners p ON p.id = s.partner_id
		WHERE s.user_id = $1 AND p.type = 'lab' AND p.status = 'active' ORDER BY p.name LIMIT 1`, userID).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		err = errNotLab
	}
	return
}

// LabView is what lab staff see: enough to take the sample, nothing more.
type LabView struct {
	Code        string    `json:"code"`
	PatientName string    `json:"patient_name"`
	NavidID     string    `json:"navid_id"`
	Age         *int      `json:"age"`
	Sex         *string   `json:"sex"`
	DoctorName  string    `json:"doctor_name"`
	Folio       string    `json:"folio_number"`
	Tests       []LabTest `json:"tests"`
	Urgent      bool      `json:"urgent"`
	DueBy       *string   `json:"due_by"`
	OrderedAt   time.Time `json:"ordered_at"`
	ResultSent  bool      `json:"result_sent"`
}

func (s *Service) labOrder(ctx context.Context, tx pgx.Tx, userID, code string, lock bool) (string, string, string, *LabView, error) {
	labID, err := labOf(ctx, tx, userID)
	if err != nil {
		return "", "", "", nil, err
	}
	code = normalizeLabCode(code)
	if code == "" {
		return "", "", "", nil, errOrderGone
	}
	sql := `SELECT o.id, o.patient_id, o.doctor_id, o.code, p.full_name, p.navid_id, p.date_of_birth, p.sex, d.full_name, d.folio_number,
		       o.urgent, to_char(o.due_by, 'YYYY-MM-DD'), o.created_at, EXISTS (SELECT 1 FROM lab_results r WHERE r.order_id = o.id)
		FROM lab_orders o JOIN patients p ON p.id = o.patient_id JOIN doctors d ON d.user_id = o.doctor_id
		WHERE o.code = $1 AND o.lab_id = $2`
	if lock {
		sql += ` FOR UPDATE OF o`
	}
	var v LabView
	var id, pid, did string
	var dob *time.Time
	err = tx.QueryRow(ctx, sql, code, labID).Scan(&id, &pid, &did, &v.Code, &v.PatientName, &v.NavidID, &dob, &v.Sex,
		&v.DoctorName, &v.Folio, &v.Urgent, &v.DueBy, &v.OrderedAt, &v.ResultSent)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", "", "", nil, errOrderGone
	}
	if err != nil {
		return "", "", "", nil, err
	}
	v.DoctorName = "Dr. " + v.DoctorName
	v.OrderedAt = v.OrderedAt.UTC()
	if dob != nil {
		a := ageOn(*dob, day(s.now()))
		v.Age = &a
	}
	orders := []LabOrder{{ID: id}}
	if err := s.withTests(ctx, tx, orders); err != nil {
		return "", "", "", nil, err
	}
	v.Tests = orders[0].Tests
	return id, pid, did, &v, nil
}

func (s *Service) LabLookup(ctx context.Context, userID, code string, ip netip.Addr) (*LabView, error) {
	var v *LabView
	err := s.tx(ctx, func(tx pgx.Tx) error {
		id, pid, _, view, err := s.labOrder(ctx, tx, userID, code, false)
		if err != nil {
			return err
		}
		v = view
		return logAccess(ctx, tx, userID, "lab", pid, "partner", "view", "lab_order", id, ip)
	})
	return v, err
}

type ResultInput struct {
	Summary  string  `json:"summary"`
	Abnormal bool    `json:"abnormal"`
	FileID   *string `json:"file_id"`
}

// SubmitResult stores the lab's result for the doctor to check. It is sent once.
func (s *Service) SubmitResult(ctx context.Context, userID, code string, in ResultInput, ip netip.Addr) (*LabView, error) {
	summary, ok := text(in.Summary, 0, 4000)
	if !ok {
		return nil, bad("bad_summary", "Keep the summary under 4,000 characters.")
	}
	if summary == "" && in.FileID == nil {
		return nil, bad("result_empty", "Add the result summary or attach the report.")
	}
	var v *LabView
	err := s.tx(ctx, func(tx pgx.Tx) error {
		id, pid, doctorID, view, err := s.labOrder(ctx, tx, userID, code, true)
		if err != nil {
			return err
		}
		if view.ResultSent {
			return errResultExist
		}
		if in.FileID != nil {
			var ok bool
			if !uuidRE.MatchString(*in.FileID) {
				return bad("bad_file", "That file isn't one you uploaded for this patient.")
			}
			if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM files WHERE id = $1 AND uploaded_by = $2
				AND (patient_id IS NULL OR patient_id = $3))`, *in.FileID, userID, pid).Scan(&ok); err != nil {
				return err
			}
			if !ok {
				return bad("bad_file", "That file isn't one you uploaded for this patient.")
			}
		}
		var sum *string
		if summary != "" {
			sum = &summary
		}
		var rid string
		if err := tx.QueryRow(ctx, `INSERT INTO lab_results (order_id, patient_id, file_id, summary, abnormal, received_at, entered_by)
			VALUES ($1, $2, $3, $4, $5, $6, $7) RETURNING id`, id, pid, in.FileID, sum, in.Abnormal, s.now(), userID).Scan(&rid); err != nil {
			return err
		}
		if err := logAccess(ctx, tx, userID, "lab", pid, "partner", "change", "lab_result", rid, ip); err != nil {
			return err
		}
		title := "Lab result to review"
		if in.Abnormal {
			title = "Abnormal lab result to review"
		}
		if _, err := notify.Add(ctx, tx, doctorID, notify.Notice{
			Kind: notify.KindLab, Title: title, Body: "A result for order " + view.Code + " is waiting for your sign-off.",
			Route: "/lab-results/" + rid, Data: map[string]string{"lab_result_id": rid, "patient_id": pid},
			DedupeKey: "lab:" + id + ":received",
		}); err != nil {
			return err
		}
		view.ResultSent = true
		v = view
		return nil
	})
	return v, err
}
