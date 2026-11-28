package records

import (
	"context"
	"errors"
	"net/netip"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

type Profile struct {
	ID          string  `json:"id"`
	NavidID     string  `json:"navid_id"`
	FullName    string  `json:"full_name"`
	DateOfBirth *string `json:"date_of_birth"`
	Age         *int    `json:"age"`
	Sex         *string `json:"sex"`
	BloodGroup  *string `json:"blood_group"`
}

type Allergy struct {
	ID         string    `json:"id"`
	Substance  string    `json:"substance"`
	DrugGroup  *string   `json:"drug_group"`
	Reaction   *string   `json:"reaction"`
	ByDoctor   bool      `json:"by_doctor"`
	CanRemove  bool      `json:"can_remove"`
	RecordedAt time.Time `json:"recorded_at"`
}

type Condition struct {
	ID         string    `json:"id"`
	Name       string    `json:"name"`
	ICD10      *string   `json:"icd10"`
	Since      *string   `json:"since"`
	ByDoctor   bool      `json:"by_doctor"`
	CanRemove  bool      `json:"can_remove"`
	RecordedAt time.Time `json:"recorded_at"`
}

type Vital struct {
	ID         string    `json:"id"`
	Kind       string    `json:"kind"`
	Value      float64   `json:"value"`
	Value2     *float64  `json:"value2,omitempty"`
	Unit       string    `json:"unit"`
	Source     string    `json:"source"`
	MeasuredAt time.Time `json:"measured_at"`
	// Flag is set for a reading well outside the usual range. It is a prompt
	// to get checked, not a diagnosis.
	Flag string `json:"flag,omitempty"`
}

type Chart struct {
	Profile    Profile     `json:"profile"`
	Allergies  []Allergy   `json:"allergies"`
	Conditions []Condition `json:"conditions"`
	Latest     []Vital     `json:"latest_vitals"` // newest of each kind
	Counts     struct {
		Visits        int `json:"visits"`
		Prescriptions int `json:"prescriptions"`
		LabResults    int `json:"lab_results"`
	} `json:"counts"`
}

func (s *Service) loadChart(ctx context.Context, q querier, viewer, patientID string) (*Chart, error) {
	var c Chart
	var dob *time.Time
	err := q.QueryRow(ctx, `SELECT id, navid_id, full_name, date_of_birth, sex, blood_group FROM patients WHERE id = $1`, patientID).
		Scan(&c.Profile.ID, &c.Profile.NavidID, &c.Profile.FullName, &dob, &c.Profile.Sex, &c.Profile.BloodGroup)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, errPatient
	}
	if err != nil {
		return nil, err
	}
	if dob != nil {
		d, a := dob.Format("2006-01-02"), ageOn(*dob, day(s.now()))
		c.Profile.DateOfBirth, c.Profile.Age = &d, &a
	}

	rows, err := q.Query(ctx, `
		SELECT a.id, a.substance, a.drug_group, a.reaction, a.created_at, coalesce(u.role::text = 'doctor', false)
		FROM allergies a LEFT JOIN users u ON u.id = a.recorded_by
		WHERE a.patient_id = $1 ORDER BY a.created_at`, patientID)
	if err != nil {
		return nil, err
	}
	c.Allergies, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (Allergy, error) {
		var a Allergy
		err := r.Scan(&a.ID, &a.Substance, &a.DrugGroup, &a.Reaction, &a.RecordedAt, &a.ByDoctor)
		a.CanRemove = !a.ByDoctor && viewer != ""
		a.RecordedAt = a.RecordedAt.UTC()
		return a, err
	})
	if err != nil {
		return nil, err
	}

	rows, err = q.Query(ctx, `
		SELECT c.id, c.name, c.icd10, to_char(c.since, 'YYYY-MM-DD'), c.created_at, coalesce(u.role::text = 'doctor', false)
		FROM conditions c LEFT JOIN users u ON u.id = c.recorded_by
		WHERE c.patient_id = $1 ORDER BY c.created_at`, patientID)
	if err != nil {
		return nil, err
	}
	c.Conditions, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (Condition, error) {
		var x Condition
		err := r.Scan(&x.ID, &x.Name, &x.ICD10, &x.Since, &x.RecordedAt, &x.ByDoctor)
		x.CanRemove = !x.ByDoctor && viewer != ""
		x.RecordedAt = x.RecordedAt.UTC()
		return x, err
	})
	if err != nil {
		return nil, err
	}

	rows, err = q.Query(ctx, `
		SELECT DISTINCT ON (kind) id, kind, value::float8, value2::float8, unit, source, measured_at
		FROM vitals WHERE patient_id = $1 ORDER BY kind, measured_at DESC`, patientID)
	if err != nil {
		return nil, err
	}
	c.Latest, err = pgx.CollectRows(rows, scanVital)
	if err != nil {
		return nil, err
	}

	err = q.QueryRow(ctx, `SELECT
		(SELECT count(*) FROM consults WHERE patient_id = $1 AND status = 'completed'),
		(SELECT count(*) FROM prescriptions WHERE patient_id = $1),
		(SELECT count(*) FROM lab_results WHERE patient_id = $1 AND released_at IS NOT NULL)`, patientID).
		Scan(&c.Counts.Visits, &c.Counts.Prescriptions, &c.Counts.LabResults)
	return &c, err
}

func scanVital(r pgx.CollectableRow) (Vital, error) {
	var v Vital
	err := r.Scan(&v.ID, &v.Kind, &v.Value, &v.Value2, &v.Unit, &v.Source, &v.MeasuredAt)
	v.MeasuredAt = v.MeasuredAt.UTC()
	v.Flag = flagFor(v.Kind, v.Value, v.Value2)
	return v, err
}

// Chart is the patient's own view (or a family member's).
func (s *Service) Chart(ctx context.Context, userID, patientID string) (*Chart, error) {
	pid, err := patientFor(ctx, s.db, userID, patientID)
	if err != nil {
		return nil, err
	}
	return s.loadChart(ctx, s.db, userID, pid)
}

// DoctorChart is the doctor's view. Each look goes in the patient's access log.
func (s *Service) DoctorChart(ctx context.Context, doctorID, patientID string, ip netip.Addr) (*Chart, error) {
	var c *Chart
	err := s.tx(ctx, func(tx pgx.Tx) error {
		if err := doctorCanSee(ctx, tx, doctorID, patientID); err != nil {
			return err
		}
		var err error
		if c, err = s.loadChart(ctx, tx, "", patientID); err != nil {
			return err
		}
		return logAccess(ctx, tx, doctorID, "doctor", patientID, "chart", "view", "chart", patientID, ip)
	})
	return c, err
}

// ---------- allergies and conditions ----------

type AllergyInput struct {
	PatientID string  `json:"patient_id"`
	Substance string  `json:"substance"`
	Reaction  *string `json:"reaction"`
}

type ConditionInput struct {
	PatientID string  `json:"patient_id"`
	Name      string  `json:"name"`
	ICD10     *string `json:"icd10"`
	Since     *string `json:"since"` // YYYY-MM-DD
}

// who is adding: the patient side, or a doctor with access.
type actor struct {
	userID, role string
	ip           netip.Addr
}

func (s *Service) target(ctx context.Context, q querier, a actor, patientID string) (string, error) {
	if a.role == "doctor" {
		if err := doctorCanSee(ctx, q, a.userID, patientID); err != nil {
			return "", err
		}
		return strings.ToLower(patientID), nil
	}
	return patientFor(ctx, q, a.userID, patientID)
}

func (s *Service) addAllergy(ctx context.Context, a actor, in AllergyInput) (*Allergy, error) {
	sub, ok := text(in.Substance, 2, 80)
	if !ok {
		return nil, bad("bad_substance", "Name the medicine, food or other thing (2 to 80 characters).")
	}
	reaction, ok := optText(in.Reaction, 200)
	if !ok {
		return nil, bad("bad_reaction", "Keep the reaction under 200 characters.")
	}
	var out Allergy
	err := s.tx(ctx, func(tx pgx.Tx) error {
		pid, err := s.target(ctx, tx, a, in.PatientID)
		if err != nil {
			return err
		}
		var n int
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM allergies WHERE patient_id = $1`, pid).Scan(&n); err != nil {
			return err
		}
		if n >= 50 {
			return bad("too_many", "That's the most allergies we can keep. Remove one first.")
		}
		var dup bool
		if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM allergies WHERE patient_id = $1 AND lower(substance) = lower($2))`,
			pid, sub).Scan(&dup); err != nil {
			return err
		}
		if dup {
			return e(409, "already_added", "That allergy is already on the record.")
		}
		// Match a drug name or a drug group so prescribing can stop on it.
		var group *string
		err = tx.QueryRow(ctx, `SELECT allergy_group FROM drugs
			WHERE allergy_group IS NOT NULL AND (lower(name) = lower($1) OR lower(allergy_group) = lower($1)) LIMIT 1`, sub).Scan(&group)
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			return err
		}
		if err := tx.QueryRow(ctx, `
			INSERT INTO allergies (patient_id, substance, drug_group, reaction, recorded_by, created_at)
			VALUES ($1, $2, $3, $4, $5, $6) RETURNING id, created_at`, pid, sub, group, reaction, a.userID, s.now()).
			Scan(&out.ID, &out.RecordedAt); err != nil {
			return err
		}
		out.Substance, out.DrugGroup, out.Reaction = sub, group, reaction
		out.ByDoctor, out.CanRemove = a.role == "doctor", a.role != "doctor"
		if a.role == "doctor" {
			return logAccess(ctx, tx, a.userID, "doctor", pid, "chart", "change", "allergy", out.ID, a.ip)
		}
		return nil
	})
	out.RecordedAt = out.RecordedAt.UTC()
	return &out, err
}

func (s *Service) addCondition(ctx context.Context, a actor, in ConditionInput) (*Condition, error) {
	name, ok := text(in.Name, 2, 120)
	if !ok {
		return nil, bad("bad_name", "Name the condition (2 to 120 characters).")
	}
	icd, ok := optText(in.ICD10, 10)
	if !ok {
		return nil, bad("bad_icd10", "That ICD-10 code looks wrong.")
	}
	if icd != nil {
		up := strings.ToUpper(*icd)
		icd = &up
	}
	var since *time.Time
	if in.Since != nil && *in.Since != "" {
		d, ok := parseDate(*in.Since)
		if !ok || d.After(day(s.now())) || d.Year() < 1900 {
			return nil, bad("bad_since", "Give the date as YYYY-MM-DD, not in the future.")
		}
		since = &d
	}
	var out Condition
	err := s.tx(ctx, func(tx pgx.Tx) error {
		pid, err := s.target(ctx, tx, a, in.PatientID)
		if err != nil {
			return err
		}
		var n int
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM conditions WHERE patient_id = $1`, pid).Scan(&n); err != nil {
			return err
		}
		if n >= 50 {
			return bad("too_many", "That's the most conditions we can keep. Remove one first.")
		}
		if err := tx.QueryRow(ctx, `
			INSERT INTO conditions (patient_id, name, icd10, since, recorded_by, created_at)
			VALUES ($1, $2, $3, $4, $5, $6) RETURNING id, to_char(since, 'YYYY-MM-DD'), created_at`,
			pid, name, icd, since, a.userID, s.now()).Scan(&out.ID, &out.Since, &out.RecordedAt); err != nil {
			return err
		}
		out.Name, out.ICD10 = name, icd
		out.ByDoctor, out.CanRemove = a.role == "doctor", a.role != "doctor"
		if a.role == "doctor" {
			return logAccess(ctx, tx, a.userID, "doctor", pid, "chart", "change", "condition", out.ID, a.ip)
		}
		return nil
	})
	out.RecordedAt = out.RecordedAt.UTC()
	return &out, err
}

func (s *Service) AddAllergy(ctx context.Context, userID string, in AllergyInput) (*Allergy, error) {
	return s.addAllergy(ctx, actor{userID: userID, role: "patient"}, in)
}

func (s *Service) DoctorAddAllergy(ctx context.Context, doctorID string, in AllergyInput, ip netip.Addr) (*Allergy, error) {
	return s.addAllergy(ctx, actor{doctorID, "doctor", ip}, in)
}

func (s *Service) AddCondition(ctx context.Context, userID string, in ConditionInput) (*Condition, error) {
	return s.addCondition(ctx, actor{userID: userID, role: "patient"}, in)
}

func (s *Service) DoctorAddCondition(ctx context.Context, doctorID string, in ConditionInput, ip netip.Addr) (*Condition, error) {
	return s.addCondition(ctx, actor{doctorID, "doctor", ip}, in)
}

// remove deletes a row the patient side added. Entries from a doctor stay.
func (s *Service) remove(ctx context.Context, table, userID, id string) error {
	if !uuidRE.MatchString(id) {
		return errNotFound
	}
	var byDoctor bool
	err := s.db.QueryRow(ctx, `SELECT coalesce(u.role::text = 'doctor', false) FROM `+table+` t
		LEFT JOIN users u ON u.id = t.recorded_by
		WHERE t.id = $2 AND t.patient_id IN (`+mine+`)`, userID, id).Scan(&byDoctor)
	if errors.Is(err, pgx.ErrNoRows) {
		return errNotFound
	}
	if err != nil {
		return err
	}
	if byDoctor {
		return errByDoctor
	}
	_, err = s.db.Exec(ctx, `DELETE FROM `+table+` WHERE id = $1`, id)
	return err
}

func (s *Service) RemoveAllergy(ctx context.Context, userID, id string) error {
	return s.remove(ctx, "allergies", userID, id)
}

func (s *Service) RemoveCondition(ctx context.Context, userID, id string) error {
	return s.remove(ctx, "conditions", userID, id)
}

// ---------- vitals ----------

type vitalRule struct {
	unit           string
	min, max       float64
	min2, max2     float64 // diastolic, bp only
	flagLo, flagHi float64 // outside these: suggest getting checked
}

// STARTER ranges for development; a clinician must review them before launch.
var vitalRules = map[string]vitalRule{
	"bp":      {"mmHg", 50, 260, 30, 160, 90, 180},
	"pulse":   {"bpm", 25, 250, 0, 0, 40, 130},
	"weight":  {"kg", 0.5, 350, 0, 0, 0, 0},
	"glucose": {"mmol/L", 1, 35, 0, 0, 3.5, 15},
	"temp":    {"°C", 30, 45, 0, 0, 35, 39.5},
}

func flagFor(kind string, v float64, v2 *float64) string {
	r, ok := vitalRules[kind]
	if !ok || r.flagHi == 0 {
		return ""
	}
	if kind == "bp" && v2 != nil && (*v2 >= 120 || *v2 < 50) {
		return "check_soon"
	}
	if v < r.flagLo || v > r.flagHi {
		return "check_soon"
	}
	return ""
}

type VitalInput struct {
	PatientID  string     `json:"patient_id"`
	Kind       string     `json:"kind"`
	Value      float64    `json:"value"`
	Value2     *float64   `json:"value2"`
	MeasuredAt *time.Time `json:"measured_at"`
}

func (s *Service) AddVital(ctx context.Context, userID string, in VitalInput) (*Vital, error) {
	r, ok := vitalRules[in.Kind]
	if !ok {
		return nil, bad("bad_kind", "Choose blood pressure, pulse, weight, blood sugar or temperature.")
	}
	if in.Value < r.min || in.Value > r.max {
		return nil, bad("out_of_range", "That reading looks wrong. Check it and try again.")
	}
	if in.Kind == "bp" {
		if in.Value2 == nil || *in.Value2 < r.min2 || *in.Value2 > r.max2 || *in.Value2 >= in.Value {
			return nil, bad("out_of_range", "Enter both numbers, top (systolic) then bottom (diastolic).")
		}
	} else {
		in.Value2 = nil
	}
	now := s.now()
	at := now
	if in.MeasuredAt != nil {
		at = *in.MeasuredAt
		if at.After(now.Add(5*time.Minute)) || at.Before(now.AddDate(-1, 0, 0)) {
			return nil, bad("bad_time", "The time can't be in the future or more than a year ago.")
		}
	}
	pid, err := patientFor(ctx, s.db, userID, in.PatientID)
	if err != nil {
		return nil, err
	}
	v := Vital{Kind: in.Kind, Value: in.Value, Value2: in.Value2, Unit: r.unit, Source: "patient", MeasuredAt: at.UTC()}
	err = s.db.QueryRow(ctx, `INSERT INTO vitals (patient_id, kind, value, value2, unit, source, measured_at, created_at)
		VALUES ($1, $2, $3, $4, $5, 'patient', $6, $7) RETURNING id`, pid, in.Kind, in.Value, in.Value2, r.unit, at, now).Scan(&v.ID)
	v.Flag = flagFor(v.Kind, v.Value, v.Value2)
	return &v, err
}

func (s *Service) Vitals(ctx context.Context, userID, patientID, kind string, limit int) ([]Vital, error) {
	if _, ok := vitalRules[kind]; kind != "" && !ok {
		return nil, bad("bad_kind", "Unknown reading type.")
	}
	if limit <= 0 || limit > 200 {
		limit = 50
	}
	pid, err := patientFor(ctx, s.db, userID, patientID)
	if err != nil {
		return nil, err
	}
	rows, err := s.db.Query(ctx, `SELECT id, kind, value::float8, value2::float8, unit, source, measured_at FROM vitals
		WHERE patient_id = $1 AND ($2 = '' OR kind = $2) ORDER BY measured_at DESC LIMIT $3`, pid, kind, limit)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, scanVital)
}
