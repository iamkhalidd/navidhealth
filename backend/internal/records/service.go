// Package records is the patient's health record: allergies, conditions,
// vitals and today's medicines, lab orders and results, reminders, family
// members, and app settings. Doctors see a patient's chart only while they
// have a visit or a lab order with them, and every look is logged.
package records

import (
	"context"
	"crypto/rand"
	"errors"
	"math/big"
	"net/http"
	"net/netip"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/navid/backend/internal/platform/httpx"
)

// SMSSender is the auth package's SMS interface, repeated to keep packages apart.
type SMSSender interface {
	Send(ctx context.Context, phone, text string) error
}

type Service struct {
	db  *pgxpool.Pool
	sms SMSSender // nil sends none
	now func() time.Time
}

func New(db *pgxpool.Pool, sms SMSSender, now func() time.Time) *Service {
	if now == nil {
		now = time.Now
	}
	return &Service{db: db, sms: sms, now: now}
}

func (s *Service) tx(ctx context.Context, fn func(pgx.Tx) error) error {
	return pgx.BeginFunc(ctx, s.db, fn)
}

type querier interface {
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
}

func e(status int, code, msg string) *httpx.Error { return httpx.NewError(status, code, msg) }

func bad(code, msg string) *httpx.Error { return e(http.StatusBadRequest, code, msg) }

var (
	errPatient   = e(http.StatusNotFound, "patient_not_found", "We couldn't find that person on your account.")
	errNoChart   = e(http.StatusNotFound, "patient_not_found", "You can see a patient's record only while you have a visit or lab order with them.")
	errNotFound  = e(http.StatusNotFound, "not_found", "We couldn't find that.")
	errByDoctor  = e(http.StatusConflict, "recorded_by_doctor", "A doctor added this. Ask them at your next visit if it should be changed.")
	errNoConsult = e(http.StatusNotFound, "consult_not_found", "We couldn't find that consult.")
	uuidRE       = regexp.MustCompile(`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$`)
)

// mine: patients the user is, or is guardian of. $1 is the user id.
const mine = `
	SELECT p.id FROM patients p WHERE p.user_id = $1
	UNION
	SELECT g.patient_id FROM patient_guardians g JOIN patients me ON me.id = g.guardian_id
	WHERE me.user_id = $1 AND g.revoked_at IS NULL`

// patientFor picks the patient a request is about. Empty means the user's own
// record; anything else must be the user or someone they manage.
func patientFor(ctx context.Context, q querier, userID, patientID string) (string, error) {
	if patientID == "" {
		var id string
		err := q.QueryRow(ctx, `SELECT id FROM patients WHERE user_id = $1`, userID).Scan(&id)
		if errors.Is(err, pgx.ErrNoRows) {
			return "", errPatient
		}
		return id, err
	}
	if !uuidRE.MatchString(patientID) {
		return "", errPatient
	}
	var ok bool
	if err := q.QueryRow(ctx, `SELECT $2::uuid IN (`+mine+`)`, userID, patientID).Scan(&ok); err != nil {
		return "", err
	}
	if !ok {
		return "", errPatient
	}
	return strings.ToLower(patientID), nil
}

// doctorCanSee: the doctor has a current or past visit, or a lab order, with the patient.
func doctorCanSee(ctx context.Context, q querier, doctorID, patientID string) error {
	if !uuidRE.MatchString(patientID) {
		return errNoChart
	}
	var ok bool
	err := q.QueryRow(ctx, `SELECT
		EXISTS (SELECT 1 FROM consults WHERE doctor_id = $1 AND patient_id = $2
		        AND status IN ('booked', 'waiting', 'in_progress', 'note_to_sign', 'completed', 'no_show'))
		OR EXISTS (SELECT 1 FROM lab_orders WHERE doctor_id = $1 AND patient_id = $2)`, doctorID, patientID).Scan(&ok)
	if err != nil {
		return err
	}
	if !ok {
		return errNoChart
	}
	return nil
}

// careUsers are the accounts that hear about a patient: the patient's own
// login and everyone who manages them.
func careUsers(ctx context.Context, q querier, patientID string) ([]string, error) {
	rows, err := q.Query(ctx, `
		SELECT user_id FROM patients WHERE id = $1 AND user_id IS NOT NULL
		UNION
		SELECT me.user_id FROM patient_guardians g JOIN patients me ON me.id = g.guardian_id
		WHERE g.patient_id = $1 AND g.revoked_at IS NULL AND me.user_id IS NOT NULL`, patientID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[string])
}

// logAccess writes the access log the patient sees in Privacy.
func logAccess(ctx context.Context, q querier, actor, role, patientID, area, action, recordType, recordID string, ip netip.Addr) error {
	var addr *netip.Addr
	if ip.IsValid() {
		addr = &ip
	}
	var rid *string
	if recordID != "" {
		rid = &recordID
	}
	_, err := q.Exec(ctx, `
		INSERT INTO access_log (actor_id, actor_role, patient_id, area, action, record_type, record_id, ip)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`, actor, role, patientID, area, action, recordType, rid, addr)
	return err
}

var lagos = func() *time.Location {
	if l, err := time.LoadLocation("Africa/Lagos"); err == nil {
		return l
	}
	return time.FixedZone("WAT", 3600)
}()

// day is the calendar date in Lagos, as midnight UTC (how pgx reads a date).
func day(t time.Time) time.Time {
	y, m, d := t.In(lagos).Date()
	return time.Date(y, m, d, 0, 0, 0, 0, time.UTC)
}

// ageOn is age in whole years on t's date.
func ageOn(dob, t time.Time) int {
	y := t.Year() - dob.Year()
	if t.Month() < dob.Month() || t.Month() == dob.Month() && t.Day() < dob.Day() {
		y--
	}
	return y
}

func parseDate(v string) (time.Time, bool) {
	d, err := time.Parse("2006-01-02", v)
	return d, err == nil
}

// text trims v and checks it is between min and max characters.
func text(v string, min, max int) (string, bool) {
	v = strings.TrimSpace(v)
	n := utf8.RuneCountInString(v)
	return v, n >= min && n <= max
}

func optText(v *string, max int) (*string, bool) {
	if v == nil {
		return nil, true
	}
	t, ok := text(*v, 0, max)
	if t == "" {
		return nil, ok
	}
	return &t, ok
}

const codeChars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

func newCode(prefix string) string {
	b := make([]byte, 8)
	for i := range b {
		n, _ := rand.Int(rand.Reader, big.NewInt(int64(len(codeChars))))
		b[i] = codeChars[n.Int64()]
	}
	return prefix + "-" + string(b[:4]) + "-" + string(b[4:])
}

// normalizeLabCode accepts what lab staff type: any case, spaces, missing dashes.
func normalizeLabCode(v string) string {
	v = strings.ToUpper(strings.NewReplacer(" ", "", "-", "").Replace(v))
	v = strings.TrimPrefix(v, "LAB")
	if len(v) != 8 {
		return ""
	}
	for _, c := range v {
		if !strings.ContainsRune(codeChars, c) {
			return ""
		}
	}
	return "LAB-" + v[:4] + "-" + v[4:]
}

func firstName(full string) string {
	if f := strings.Fields(full); len(f) > 0 {
		return f[0]
	}
	return "your family member"
}
