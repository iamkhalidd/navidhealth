package privacy

import (
	"context"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5"
)

// Record is everything an export holds about one patient.
type Record struct {
	MadeAt     time.Time
	ID         string
	NavidID    string
	Name       string
	BirthDate  *time.Time
	Sex        *string
	BloodGroup *string
	Phone      *string // only for the account holder's own record

	Allergies     []allergy
	Conditions    []condition
	Vitals        []vital
	Visits        []visit
	Prescriptions []prescription
	Labs          []labOrder
	Consents      []consent
	Payments      []payment
	Messages      []message
	Access        []Entry
}

type allergy struct {
	ID, Substance string
	Reaction      *string
	ByDoctor      bool
	At            time.Time
}

type condition struct {
	ID, Name string
	ICD10    *string
	Since    *time.Time
	ByDoctor bool
	At       time.Time
}

type vital struct {
	ID, Kind, Unit, Source string
	Value                  float64
	Value2                 *float64
	At                     time.Time
}

type visit struct {
	ID, Doctor, Specialty, Mode, Status, Reason string
	Start, End                                  time.Time
	Note                                        *note
}

type note struct {
	Subjective, Objective, Assessment, Plan string
	ICD10, Advice                           []string
	FollowUp, WarningSigns                  *string
	SignedAt                                time.Time
}

type prescription struct {
	ID, Code, Status, Doctor string
	VisitID                  *string
	SignedAt, ValidUntil     time.Time
	Items                    []rxItem
}

type rxItem struct {
	ID, Drug, Dose, Frequency, Quantity string
	Days                                int
	Instructions                        *string
}

type labOrder struct {
	ID, Code, Doctor, Lab string
	VisitID               *string
	Tests                 []string
	At                    time.Time
	Result                *labResult
}

type labResult struct {
	ID               string
	Summary, Comment *string
	Abnormal         bool
	Critical         bool
	ReleasedAt       time.Time
}

type consent struct {
	Version                                        string
	RecordConsults, AINotes, ShareGP, HelpResearch bool
	At                                             time.Time
}

type payment struct {
	Reference, Method, Status string
	AmountKobo                int64
	PaidAt                    *time.Time
	At                        time.Time
}

type message struct {
	ID, From, Body string
	FromPatient    bool
	At             time.Time
}

const maxExportMessages = 5000

// collect reads the patient's whole record. withPhone adds the account phone.
func collect(ctx context.Context, q querier, patientID string, withPhone bool, now time.Time) (*Record, error) {
	r := &Record{MadeAt: now, ID: patientID}
	err := q.QueryRow(ctx, `
		SELECT p.navid_id, p.full_name, p.date_of_birth, p.sex, p.blood_group, CASE WHEN $2 THEN u.phone END
		FROM patients p LEFT JOIN users u ON u.id = p.user_id WHERE p.id = $1`, patientID, withPhone).
		Scan(&r.NavidID, &r.Name, &r.BirthDate, &r.Sex, &r.BloodGroup, &r.Phone)
	if err != nil {
		return nil, err
	}

	if r.Allergies, err = list(ctx, q, `
		SELECT a.id, a.substance, a.reaction, coalesce(u.role = 'doctor', false), a.created_at
		FROM allergies a LEFT JOIN users u ON u.id = a.recorded_by
		WHERE a.patient_id = $1 ORDER BY a.created_at`, patientID, func(r pgx.Row) (allergy, error) {
		var x allergy
		return x, r.Scan(&x.ID, &x.Substance, &x.Reaction, &x.ByDoctor, &x.At)
	}); err != nil {
		return nil, err
	}
	if r.Conditions, err = list(ctx, q, `
		SELECT c.id, c.name, c.icd10, c.since, coalesce(u.role = 'doctor', false), c.created_at
		FROM conditions c LEFT JOIN users u ON u.id = c.recorded_by
		WHERE c.patient_id = $1 ORDER BY c.created_at`, patientID, func(r pgx.Row) (condition, error) {
		var x condition
		return x, r.Scan(&x.ID, &x.Name, &x.ICD10, &x.Since, &x.ByDoctor, &x.At)
	}); err != nil {
		return nil, err
	}
	if r.Vitals, err = list(ctx, q, `
		SELECT id, kind, unit, source, value::float8, value2::float8, measured_at
		FROM vitals WHERE patient_id = $1 ORDER BY measured_at`, patientID, func(r pgx.Row) (vital, error) {
		var x vital
		return x, r.Scan(&x.ID, &x.Kind, &x.Unit, &x.Source, &x.Value, &x.Value2, &x.At)
	}); err != nil {
		return nil, err
	}

	// Visits that happened or are coming; holds that lapsed are left out.
	if r.Visits, err = list(ctx, q, `
		SELECT c.id, d.title || ' ' || d.full_name, d.specialty, c.mode::text, c.status::text, c.reason,
		       lower(c.during), upper(c.during),
		       n.signed_at IS NOT NULL, coalesce(n.subjective, ''), coalesce(n.objective, ''), coalesce(n.assessment, ''),
		       coalesce(n.plan, ''), coalesce(n.icd10_codes, '{}'), coalesce(n.advice, '{}'), n.follow_up, n.warning_signs, n.signed_at
		FROM consults c JOIN doctors d ON d.user_id = c.doctor_id
		LEFT JOIN consult_notes n ON n.consult_id = c.id AND n.signed_at IS NOT NULL
		WHERE c.patient_id = $1 AND c.status NOT IN ('held', 'expired')
		ORDER BY lower(c.during)`, patientID, func(r pgx.Row) (visit, error) {
		var x visit
		var signed bool
		var n note
		var at *time.Time
		err := r.Scan(&x.ID, &x.Doctor, &x.Specialty, &x.Mode, &x.Status, &x.Reason, &x.Start, &x.End,
			&signed, &n.Subjective, &n.Objective, &n.Assessment, &n.Plan, &n.ICD10, &n.Advice, &n.FollowUp, &n.WarningSigns, &at)
		if signed && at != nil {
			n.SignedAt = *at
			x.Note = &n
		}
		return x, err
	}); err != nil {
		return nil, err
	}

	if r.Prescriptions, err = list(ctx, q, `
		SELECT rx.id, rx.code, rx.status::text, d.title || ' ' || d.full_name, rx.consult_id, rx.signed_at, rx.valid_until
		FROM prescriptions rx JOIN doctors d ON d.user_id = rx.doctor_id
		WHERE rx.patient_id = $1 ORDER BY rx.signed_at`, patientID, func(r pgx.Row) (prescription, error) {
		var x prescription
		return x, r.Scan(&x.ID, &x.Code, &x.Status, &x.Doctor, &x.VisitID, &x.SignedAt, &x.ValidUntil)
	}); err != nil {
		return nil, err
	}
	for i := range r.Prescriptions {
		rx := &r.Prescriptions[i]
		if rx.Items, err = list(ctx, q, `
			SELECT id, drug_name, dose, frequency, quantity, duration_days, instructions
			FROM prescription_items WHERE prescription_id = $1 ORDER BY position, drug_name`, rx.ID, func(r pgx.Row) (rxItem, error) {
			var x rxItem
			return x, r.Scan(&x.ID, &x.Drug, &x.Dose, &x.Frequency, &x.Quantity, &x.Days, &x.Instructions)
		}); err != nil {
			return nil, err
		}
	}

	// Results show only once the doctor has released them, as in the app.
	if r.Labs, err = list(ctx, q, `
		SELECT o.id, o.code, d.title || ' ' || d.full_name, pr.name, o.consult_id, o.created_at,
		       ARRAY(SELECT t.name FROM lab_order_tests ot JOIN lab_tests t ON t.id = ot.test_id WHERE ot.order_id = o.id ORDER BY t.name),
		       lr.id, lr.summary, lr.doctor_comment, coalesce(lr.abnormal, false), coalesce(lr.critical, false), lr.released_at
		FROM lab_orders o JOIN doctors d ON d.user_id = o.doctor_id JOIN partners pr ON pr.id = o.lab_id
		LEFT JOIN lab_results lr ON lr.order_id = o.id AND lr.released_at IS NOT NULL
		WHERE o.patient_id = $1 ORDER BY o.created_at`, patientID, func(r pgx.Row) (labOrder, error) {
		var x labOrder
		var res labResult
		var rid *string
		var rel *time.Time
		err := r.Scan(&x.ID, &x.Code, &x.Doctor, &x.Lab, &x.VisitID, &x.At, &x.Tests,
			&rid, &res.Summary, &res.Comment, &res.Abnormal, &res.Critical, &rel)
		if rid != nil && rel != nil {
			res.ID, res.ReleasedAt = *rid, *rel
			x.Result = &res
		}
		return x, err
	}); err != nil {
		return nil, err
	}

	if r.Consents, err = list(ctx, q, `
		SELECT version, record_consults, ai_notes, share_with_gp, help_research, accepted_at
		FROM consents WHERE patient_id = $1 ORDER BY accepted_at`, patientID, func(r pgx.Row) (consent, error) {
		var x consent
		return x, r.Scan(&x.Version, &x.RecordConsults, &x.AINotes, &x.ShareGP, &x.HelpResearch, &x.At)
	}); err != nil {
		return nil, err
	}
	if r.Payments, err = list(ctx, q, `
		SELECT p.reference, p.method::text, p.status::text, p.amount_kobo, p.paid_at, p.created_at
		FROM payments p JOIN consults c ON c.id = p.consult_id
		WHERE c.patient_id = $1 AND p.status <> 'pending' ORDER BY p.created_at`, patientID, func(r pgx.Row) (payment, error) {
		var x payment
		return x, r.Scan(&x.Reference, &x.Method, &x.Status, &x.AmountKobo, &x.PaidAt, &x.At)
	}); err != nil {
		return nil, err
	}
	if r.Messages, err = list(ctx, q, `
		SELECT m.id, coalesce(d.title || ' ' || d.full_name, nullif(sp.full_name, ''), 'Family member'), d.user_id IS NULL, m.body, m.created_at
		FROM conversations cv JOIN messages m ON m.conversation_id = cv.id
		LEFT JOIN doctors d ON d.user_id = m.sender_id
		LEFT JOIN patients sp ON sp.user_id = m.sender_id
		WHERE cv.patient_id = $1 AND m.body <> ''
		ORDER BY m.created_at DESC LIMIT `+strconv.Itoa(maxExportMessages), patientID, func(r pgx.Row) (message, error) {
		var x message
		return x, r.Scan(&x.ID, &x.From, &x.FromPatient, &x.Body, &x.At)
	}); err != nil {
		return nil, err
	}
	for i, j := 0, len(r.Messages)-1; i < j; i, j = i+1, j-1 { // oldest first
		r.Messages[i], r.Messages[j] = r.Messages[j], r.Messages[i]
	}
	return r, nil
}

func list[T any](ctx context.Context, q querier, sql string, arg any, scan func(pgx.Row) (T, error)) ([]T, error) {
	rows, err := q.Query(ctx, sql, arg)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (T, error) { return scan(r) })
}
