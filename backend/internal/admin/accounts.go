package admin

import (
	"context"
	"net/netip"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/auth"
)

// Doctor and patient accounts: find them, see how they use Navid, and
// pause or restore them. Admins never see reasons for visits or notes.

// ---------- doctors ----------

type DoctorRow struct {
	ID            string     `json:"id"`
	Name          string     `json:"name"` // "Dr. Kemi Adeyemi"
	Specialty     string     `json:"specialty"`
	Folio         string     `json:"folio_number"`
	Status        string     `json:"status"` // approved, suspended, rejected, applied, more_info
	Phone         string     `json:"phone"`  // masked
	Email         string     `json:"email"`  // masked
	Fee           string     `json:"fee"`
	Rating        float64    `json:"rating"` // 0 when none yet
	Ratings       int        `json:"ratings"`
	Consults      int        `json:"consults"` // completed
	Upcoming      int        `json:"upcoming"` // booked from now on
	Online        bool       `json:"online"`
	ApprovedAt    *time.Time `json:"approved_at"`
	LastConsultAt *time.Time `json:"last_consult_at"`
}

const doctorSelect = `
	SELECT d.user_id, d.title || ' ' || d.full_name, d.specialty, d.folio_number, d.status::text,
	       u.phone, u.email::text, d.fee_kobo, d.rating_sum, d.rating_count, d.online, d.approved_at,
	       (SELECT count(*) FROM consults c WHERE c.doctor_id = d.user_id AND c.status = 'completed'),
	       (SELECT count(*) FROM consults c WHERE c.doctor_id = d.user_id
	          AND c.status IN ('booked', 'waiting') AND upper(c.during) > $1),
	       (SELECT max(lower(c.during)) FROM consults c WHERE c.doctor_id = d.user_id AND c.status = 'completed')
	FROM doctors d JOIN users u ON u.id = d.user_id`

func scanDoctor(r pgx.Row) (*DoctorRow, error) {
	var d DoctorRow
	var phone, email *string
	var fee int64
	var sum int
	if err := r.Scan(&d.ID, &d.Name, &d.Specialty, &d.Folio, &d.Status, &phone, &email, &fee, &sum, &d.Ratings,
		&d.Online, &d.ApprovedAt, &d.Consults, &d.Upcoming, &d.LastConsultAt); err != nil {
		return nil, err
	}
	d.Phone, d.Email, d.Fee = maskPhone(phone), maskEmail(email), naira(fee)
	if d.Ratings > 0 {
		d.Rating = round1(float64(sum) / float64(d.Ratings))
	}
	d.ApprovedAt, d.LastConsultAt = utc(d.ApprovedAt), utc(d.LastConsultAt)
	return &d, nil
}

var doctorFilters = map[string]string{
	"":          `d.status IN ('approved', 'suspended')`,
	"approved":  `d.status = 'approved'`,
	"suspended": `d.status = 'suspended'`,
	"rejected":  `d.status = 'rejected'`,
	"all":       `true`,
}

// Doctors lists doctors by status, matching q against name, folio or
// specialty. Applicants waiting for a decision are on the approvals page.
func (s *Service) Doctors(ctx context.Context, status, q string) ([]*DoctorRow, error) {
	where, ok := doctorFilters[status]
	if !ok {
		return nil, bad("bad_status", "Pick approved, suspended, rejected or all.")
	}
	args := []any{s.now()}
	if q = clean(q, 80); q != "" {
		args = append(args, "%"+likeEscape(q)+"%")
		where += ` AND (d.full_name ILIKE $2 OR d.folio_number ILIKE $2 OR d.specialty ILIKE $2)`
	}
	rows, err := s.db.Query(ctx, doctorSelect+` WHERE `+where+` ORDER BY d.status = 'suspended' DESC, d.full_name LIMIT 300`, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	list := []*DoctorRow{}
	for rows.Next() {
		d, err := scanDoctor(rows)
		if err != nil {
			return nil, err
		}
		list = append(list, d)
	}
	return list, rows.Err()
}

type ConsultLine struct {
	At     time.Time `json:"at"`
	Mode   string    `json:"mode"`
	Status string    `json:"status"`
	Price  string    `json:"price"`
	With   string    `json:"with,omitempty"`    // the doctor, on a patient's page
	Paid   string    `json:"payment,omitempty"` // payment status, on a patient's page
}

type ReviewLine struct {
	At       time.Time `json:"at"`
	Decision string    `json:"decision"`
	By       string    `json:"by"`
	Reason   *string   `json:"reason"`
}

type DoctorDetail struct {
	DoctorRow
	Years           int           `json:"years"`
	Bio             string        `json:"bio"`
	Languages       []string      `json:"languages"`
	Modes           []string      `json:"modes"`
	SuspendedReason *string       `json:"suspended_reason"`
	SuspendedAt     *time.Time    `json:"suspended_at"`
	Recent          []ConsultLine `json:"recent_consults"`
	Reviews         []ReviewLine  `json:"reviews"`
}

// Doctor is one doctor's account page. Opening it is logged.
func (s *Service) Doctor(ctx context.Context, adminID, id string, ip netip.Addr) (*DoctorDetail, error) {
	d, err := s.doctor(ctx, s.db, id)
	if err != nil {
		return nil, err
	}
	if err := logAccess(ctx, s.db, adminID, "", "account", "view", "doctor", id, ip, ""); err != nil {
		return nil, err
	}
	return d, nil
}

func (s *Service) doctor(ctx context.Context, q querier, id string) (*DoctorDetail, error) {
	if !isUUID(id) {
		return nil, errNotFound
	}
	row, err := scanDoctor(q.QueryRow(ctx, doctorSelect+` WHERE d.user_id = $2`, s.now(), id))
	if err != nil {
		return nil, notFound(err)
	}
	d := &DoctorDetail{DoctorRow: *row}
	if err := q.QueryRow(ctx, `
		SELECT d.years, coalesce(d.bio, ''), d.languages, d.modes::text[], u.suspended_reason, u.suspended_at
		FROM doctors d JOIN users u ON u.id = d.user_id WHERE d.user_id = $1`, id).
		Scan(&d.Years, &d.Bio, &d.Languages, &d.Modes, &d.SuspendedReason, &d.SuspendedAt); err != nil {
		return nil, err
	}
	d.SuspendedAt = utc(d.SuspendedAt)
	rows, err := q.Query(ctx, `
		SELECT lower(c.during), c.mode::text, c.status::text, c.price_kobo
		FROM consults c WHERE c.doctor_id = $1 AND c.status <> 'held'
		ORDER BY lower(c.during) DESC LIMIT 20`, id)
	if err != nil {
		return nil, err
	}
	d.Recent, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (ConsultLine, error) {
		var c ConsultLine
		var kobo int64
		err := r.Scan(&c.At, &c.Mode, &c.Status, &kobo)
		c.At, c.Price = c.At.UTC(), naira(kobo)
		return c, err
	})
	if err != nil {
		return nil, err
	}
	rows, err = q.Query(ctx, `
		SELECT r.created_at, r.decision, coalesce(nullif(a.display_name, ''), a.email::text, 'Navid admin'), r.reason
		FROM doctor_reviews r JOIN users a ON a.id = r.admin_id
		WHERE r.doctor_id = $1 ORDER BY r.created_at DESC LIMIT 20`, id)
	if err != nil {
		return nil, err
	}
	d.Reviews, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (ReviewLine, error) {
		var l ReviewLine
		err := r.Scan(&l.At, &l.Decision, &l.By, &l.Reason)
		l.At = l.At.UTC()
		return l, err
	})
	return d, err
}

type DoctorChange struct {
	Doctor *DoctorDetail `json:"doctor"`
	// Upcoming bookings the doctor had when suspended. Support rebooks them.
	Upcoming int `json:"upcoming"`
}

// SuspendDoctor hides an approved doctor from patients and signs them out.
// Their bookings stay; the result says how many need rebooking.
func (s *Service) SuspendDoctor(ctx context.Context, adminID, id, reason string, ip netip.Addr) (*DoctorChange, error) {
	if reason = clean(reason, 500); reason == "" {
		return nil, bad("reason_required", "Say why. The doctor's account page and the audit log keep it.")
	}
	return s.doctorChange(ctx, adminID, id, func(tx pgx.Tx, status string) error {
		if status != "approved" {
			return conflict("not_approved", "Only an approved doctor can be suspended.")
		}
		if _, err := tx.Exec(ctx, `UPDATE doctors SET status = 'suspended', online = false WHERE user_id = $1`, id); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE users SET status = 'suspended', suspended_reason = $2, suspended_at = $3 WHERE id = $1`,
			id, reason, s.now()); err != nil {
			return err
		}
		if _, err := s.endSessions(ctx, tx, id, "", ""); err != nil {
			return err
		}
		return logAccess(ctx, tx, adminID, "", "account", "change", "doctor_suspended", id, ip, reason)
	})
}

// ReinstateDoctor lets a suspended doctor sign in and be booked again.
func (s *Service) ReinstateDoctor(ctx context.Context, adminID, id, reason string, ip netip.Addr) (*DoctorChange, error) {
	reason = clean(reason, 500)
	return s.doctorChange(ctx, adminID, id, func(tx pgx.Tx, status string) error {
		if status != "suspended" {
			return conflict("not_suspended", "This doctor isn't suspended.")
		}
		if _, err := tx.Exec(ctx, `UPDATE doctors SET status = 'approved' WHERE user_id = $1`, id); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE users SET status = 'active', suspended_reason = NULL, suspended_at = NULL,
			failed_logins = 0, locked_until = NULL WHERE id = $1`, id); err != nil {
			return err
		}
		return logAccess(ctx, tx, adminID, "", "account", "change", "doctor_reinstated", id, ip, reason)
	})
}

func (s *Service) doctorChange(ctx context.Context, adminID, id string, fn func(pgx.Tx, string) error) (*DoctorChange, error) {
	if !isUUID(id) {
		return nil, errNotFound
	}
	var out *DoctorChange
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var status string
		if err := tx.QueryRow(ctx, `SELECT status::text FROM doctors WHERE user_id = $1 FOR UPDATE`, id).Scan(&status); err != nil {
			return notFound(err)
		}
		if err := fn(tx, status); err != nil {
			return err
		}
		d, err := s.doctor(ctx, tx, id)
		if err != nil {
			return err
		}
		out = &DoctorChange{Doctor: d, Upcoming: d.Upcoming}
		return nil
	})
	return out, err
}

// ---------- patients ----------

type PatientRow struct {
	ID        string    `json:"id"` // the patient record
	NavidID   string    `json:"navid_id"`
	Name      string    `json:"name"`
	Age       *int      `json:"age"`
	Sex       *string   `json:"sex"`
	Phone     string    `json:"phone"` // masked
	Email     string    `json:"email"` // masked
	Status    string    `json:"status"`
	Login     bool      `json:"has_login"` // false for children booked by a guardian
	Consults  int       `json:"consults"`
	CreatedAt time.Time `json:"created_at"`
}

const patientSelect = `
	SELECT p.id, p.navid_id, p.full_name, date_part('year', age($1::timestamptz, p.date_of_birth))::int, p.sex,
	       u.phone, u.email::text, u.status::text, p.closed_at IS NOT NULL, u.id IS NOT NULL,
	       (SELECT count(*) FROM consults c WHERE c.patient_id = p.id AND c.status NOT IN ('held', 'expired')),
	       p.created_at
	FROM patients p LEFT JOIN users u ON u.id = p.user_id`

func scanPatient(r pgx.Row) (*PatientRow, error) {
	var p PatientRow
	var phone, email, status *string
	var closed bool
	if err := r.Scan(&p.ID, &p.NavidID, &p.Name, &p.Age, &p.Sex, &phone, &email, &status, &closed, &p.Login,
		&p.Consults, &p.CreatedAt); err != nil {
		return nil, err
	}
	p.Phone, p.Email, p.CreatedAt = maskPhone(phone), maskEmail(email), p.CreatedAt.UTC()
	switch {
	case closed:
		p.Status = "closed"
	case status == nil:
		p.Status = "no_login"
	default:
		p.Status = *status
	}
	return &p, nil
}

// Patients finds patients by Navid ID, phone, email or name. There is no
// browsing: support looks up the person they are talking to.
func (s *Service) Patients(ctx context.Context, q string) ([]*PatientRow, error) {
	q = clean(q, 80)
	if len([]rune(q)) < 2 {
		return nil, bad("search_required", "Search by Navid ID, phone number, email or name.")
	}
	args := []any{s.now(), strings.ToUpper(q), strings.ToLower(q), "%" + likeEscape(q) + "%"}
	where := `p.navid_id = $2 OR lower(u.email::text) = $3 OR p.full_name ILIKE $4`
	if phone, err := auth.NormalizePhone(q); err == nil {
		args = append(args, phone)
		where += ` OR u.phone = $5`
	}
	rows, err := s.db.Query(ctx, patientSelect+` WHERE (`+where+`) ORDER BY p.navid_id = $2 DESC, p.full_name LIMIT 50`, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	list := []*PatientRow{}
	for rows.Next() {
		p, err := scanPatient(rows)
		if err != nil {
			return nil, err
		}
		list = append(list, p)
	}
	return list, rows.Err()
}

type FamilyLine struct {
	ID       string `json:"id"`
	NavidID  string `json:"navid_id"`
	Name     string `json:"name"`
	Relation string `json:"relation"`
	// guardian: they can book for this patient; dependent: this patient books for them.
	Kind string `json:"kind"`
}

type PatientDetail struct {
	PatientRow
	SuspendedReason     *string       `json:"suspended_reason"`
	SuspendedAt         *time.Time    `json:"suspended_at"`
	DeletionRequestedAt *time.Time    `json:"deletion_requested_at"`
	Devices             int           `json:"devices"` // signed in now
	Family              []FamilyLine  `json:"family"`
	Recent              []ConsultLine `json:"recent_consults"`
}

// Patient is one patient's account page. Opening it is logged, and the
// patient sees it in their privacy page.
func (s *Service) Patient(ctx context.Context, adminID, id string, ip netip.Addr) (*PatientDetail, error) {
	p, err := s.patient(ctx, s.db, id)
	if err != nil {
		return nil, err
	}
	if err := logAccess(ctx, s.db, adminID, id, "account", "view", "patient", id, ip, ""); err != nil {
		return nil, err
	}
	return p, nil
}

func (s *Service) patient(ctx context.Context, q querier, id string) (*PatientDetail, error) {
	if !isUUID(id) {
		return nil, errNotFound
	}
	row, err := scanPatient(q.QueryRow(ctx, patientSelect+` WHERE p.id = $2`, s.now(), id))
	if err != nil {
		return nil, notFound(err)
	}
	p := &PatientDetail{PatientRow: *row}
	if err := q.QueryRow(ctx, `
		SELECT u.suspended_reason, u.suspended_at, u.deletion_requested_at,
		       (SELECT count(*) FROM sessions s WHERE s.user_id = u.id AND s.revoked_at IS NULL AND s.expires_at > $2)
		FROM patients p LEFT JOIN users u ON u.id = p.user_id WHERE p.id = $1`, id, s.now()).
		Scan(&p.SuspendedReason, &p.SuspendedAt, &p.DeletionRequestedAt, &p.Devices); err != nil {
		return nil, err
	}
	p.SuspendedAt, p.DeletionRequestedAt = utc(p.SuspendedAt), utc(p.DeletionRequestedAt)
	rows, err := q.Query(ctx, `
		SELECT o.id, o.navid_id, o.full_name, g.relation, 'guardian'
		FROM patient_guardians g JOIN patients o ON o.id = g.guardian_id
		WHERE g.patient_id = $1 AND g.revoked_at IS NULL
		UNION ALL
		SELECT o.id, o.navid_id, o.full_name, g.relation, 'dependent'
		FROM patient_guardians g JOIN patients o ON o.id = g.patient_id
		WHERE g.guardian_id = $1 AND g.revoked_at IS NULL
		ORDER BY 3`, id)
	if err != nil {
		return nil, err
	}
	p.Family, err = pgx.CollectRows(rows, pgx.RowToStructByPos[FamilyLine])
	if err != nil {
		return nil, err
	}
	rows, err = q.Query(ctx, `
		SELECT lower(c.during), c.mode::text, c.status::text, c.price_kobo, d.title || ' ' || d.full_name,
		       coalesce((SELECT pm.status::text FROM payments pm WHERE pm.consult_id = c.id ORDER BY pm.created_at DESC LIMIT 1), 'unpaid')
		FROM consults c JOIN doctors d ON d.user_id = c.doctor_id
		WHERE c.patient_id = $1 AND c.status NOT IN ('held', 'expired')
		ORDER BY lower(c.during) DESC LIMIT 20`, id)
	if err != nil {
		return nil, err
	}
	p.Recent, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (ConsultLine, error) {
		var c ConsultLine
		var kobo int64
		err := r.Scan(&c.At, &c.Mode, &c.Status, &kobo, &c.With, &c.Paid)
		c.At, c.Price = c.At.UTC(), naira(kobo)
		return c, err
	})
	return p, err
}

// SuspendPatient stops a patient signing in and signs them out everywhere.
func (s *Service) SuspendPatient(ctx context.Context, adminID, id, reason string, ip netip.Addr) (*PatientDetail, error) {
	if reason = clean(reason, 500); reason == "" {
		return nil, bad("reason_required", "Say why. The patient's account page and the audit log keep it.")
	}
	return s.patientChange(ctx, adminID, id, func(tx pgx.Tx, userID, status string) error {
		if status != "active" {
			return conflict("not_active", "Only an active account can be suspended.")
		}
		if _, err := tx.Exec(ctx, `UPDATE users SET status = 'suspended', suspended_reason = $2, suspended_at = $3 WHERE id = $1`,
			userID, reason, s.now()); err != nil {
			return err
		}
		if _, err := s.endSessions(ctx, tx, userID, "", ""); err != nil {
			return err
		}
		return logAccess(ctx, tx, adminID, id, "account", "change", "patient_suspended", id, ip, reason)
	})
}

// ReactivatePatient lets a suspended patient sign in again.
func (s *Service) ReactivatePatient(ctx context.Context, adminID, id, reason string, ip netip.Addr) (*PatientDetail, error) {
	reason = clean(reason, 500)
	return s.patientChange(ctx, adminID, id, func(tx pgx.Tx, userID, status string) error {
		if status != "suspended" {
			return conflict("not_suspended", "This account isn't suspended.")
		}
		if _, err := tx.Exec(ctx, `UPDATE users SET status = 'active', suspended_reason = NULL, suspended_at = NULL WHERE id = $1`, userID); err != nil {
			return err
		}
		return logAccess(ctx, tx, adminID, id, "account", "change", "patient_reactivated", id, ip, reason)
	})
}

// SignOutPatient ends every session, e.g. after a lost phone.
func (s *Service) SignOutPatient(ctx context.Context, adminID, id string, ip netip.Addr) (*PatientDetail, error) {
	return s.patientChange(ctx, adminID, id, func(tx pgx.Tx, userID, _ string) error {
		if _, err := s.endSessions(ctx, tx, userID, "", ""); err != nil {
			return err
		}
		return logAccess(ctx, tx, adminID, id, "account", "change", "patient_signed_out", id, ip, "")
	})
}

func (s *Service) patientChange(ctx context.Context, adminID, id string, fn func(tx pgx.Tx, userID, status string) error) (*PatientDetail, error) {
	if !isUUID(id) {
		return nil, errNotFound
	}
	var out *PatientDetail
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var userID, status *string
		if err := tx.QueryRow(ctx, `
			SELECT u.id, u.status::text FROM patients p LEFT JOIN users u ON u.id = p.user_id
			WHERE p.id = $1 FOR UPDATE OF p`, id).Scan(&userID, &status); err != nil {
			return notFound(err)
		}
		if userID == nil {
			return conflict("no_login", "This patient has no sign-in of their own. Their guardian's account is the one to change.")
		}
		if *status == "deleted" || *status == "deletion_pending" {
			return conflict("account_closing", "This account is being deleted at the patient's request.")
		}
		if _, err := tx.Exec(ctx, `SELECT 1 FROM users WHERE id = $1 FOR UPDATE`, *userID); err != nil {
			return err
		}
		if err := fn(tx, *userID, *status); err != nil {
			return err
		}
		p, err := s.patient(ctx, tx, id)
		out = p
		return err
	})
	return out, err
}

// ---------- helpers ----------

// maskEmail keeps the first letter and the domain: "c•••@gmail.com".
func maskEmail(e *string) string {
	if e == nil || *e == "" {
		return ""
	}
	at := strings.LastIndexByte(*e, '@')
	if at < 1 {
		return "•••"
	}
	return (*e)[:1] + "•••" + (*e)[at:]
}

func likeEscape(s string) string {
	return strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(s)
}

func utc(t *time.Time) *time.Time {
	if t == nil {
		return nil
	}
	v := t.UTC()
	return &v
}
