// Package clinical holds what a doctor writes and signs: consult notes,
// prescriptions (with safety checks), escalations, the patient's visit
// summary, and the pharmacy's code check.
package clinical

import (
	"context"
	"errors"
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

var (
	errConsultGone = e(http.StatusNotFound, "not_found", "We couldn't find that consult.")
	errBadBody     = e(http.StatusBadRequest, "bad_body", "Some details are missing or wrong.")
	uuidRE         = regexp.MustCompile(`^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`)
)

// mine: patients the user is, or is guardian of. $1 is the user id.
const mine = `
	SELECT p.id FROM patients p WHERE p.user_id = $1
	UNION
	SELECT g.patient_id FROM patient_guardians g JOIN patients me ON me.id = g.guardian_id
	WHERE me.user_id = $1 AND g.revoked_at IS NULL`

// consultRef is what this package needs to know about a consult.
type consultRef struct {
	ID, PatientID, DoctorID, BookedBy string
	PatientUser                       *string
	Status, Mode                      string
	Start                             time.Time
	DoctorName, DoctorTitle, Folio    string
	PatientName                       string
	DOB                               *time.Time
}

func (c *consultRef) patientSide() []string {
	out := []string{c.BookedBy}
	if c.PatientUser != nil {
		out = append(out, *c.PatientUser)
	}
	return out
}

func (c *consultRef) everyone() []string { return append(c.patientSide(), c.DoctorID) }

// ageOn is the patient's age in whole years, or -1 when unknown.
func (c *consultRef) ageOn(t time.Time) int {
	if c.DOB == nil {
		return -1
	}
	y := t.Year() - c.DOB.Year()
	if t.Month() < c.DOB.Month() || t.Month() == c.DOB.Month() && t.Day() < c.DOB.Day() {
		y--
	}
	return y
}

const consultRefSelect = `
	SELECT c.id, c.patient_id, c.doctor_id, c.booked_by, p.user_id, c.status::text, c.mode::text, lower(c.during),
	       d.full_name, d.title, d.folio_number, p.full_name, p.date_of_birth
	FROM consults c JOIN patients p ON p.id = c.patient_id JOIN doctors d ON d.user_id = c.doctor_id`

func scanRef(row pgx.Row) (*consultRef, error) {
	var c consultRef
	err := row.Scan(&c.ID, &c.PatientID, &c.DoctorID, &c.BookedBy, &c.PatientUser, &c.Status, &c.Mode, &c.Start,
		&c.DoctorName, &c.DoctorTitle, &c.Folio, &c.PatientName, &c.DOB)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, errConsultGone
	}
	return &c, err
}

// doctorConsult loads one of the doctor's own consults. lock: FOR UPDATE.
func (s *Service) doctorConsult(ctx context.Context, q querier, doctorID, id string, lock bool) (*consultRef, error) {
	if !uuidRE.MatchString(id) {
		return nil, errConsultGone
	}
	sql := consultRefSelect + ` WHERE c.id = $2 AND c.doctor_id = $1`
	if lock {
		sql += ` FOR UPDATE OF c`
	}
	return scanRef(q.QueryRow(ctx, sql, doctorID, id))
}

// patientConsult loads a consult the user booked or is the patient (or guardian) on.
func (s *Service) patientConsult(ctx context.Context, q querier, userID, id string) (*consultRef, error) {
	if !uuidRE.MatchString(id) {
		return nil, errConsultGone
	}
	return scanRef(q.QueryRow(ctx, consultRefSelect+`
		WHERE c.id = $2 AND (c.booked_by = $1 OR c.patient_id IN (`+mine+`))`, userID, id))
}

// logAccess writes the chart access log the patient sees in Privacy.
func logAccess(ctx context.Context, q querier, actor, role, patientID, area, action, recordType, recordID string, ip netip.Addr) error {
	var addr *netip.Addr
	if ip.IsValid() {
		addr = &ip
	}
	_, err := q.Exec(ctx, `
		INSERT INTO access_log (actor_id, actor_role, patient_id, area, action, record_type, record_id, ip)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`, actor, role, patientID, area, action, recordType, nullUUID(recordID), addr)
	return err
}

func nullUUID(v string) *string {
	if v == "" {
		return nil
	}
	return &v
}

func clip(v string, n int) string {
	v = strings.TrimSpace(v)
	if utf8.RuneCountInString(v) > n {
		v = string([]rune(v)[:n])
	}
	return v
}

func uniq(v []string) []string {
	seen := map[string]bool{}
	out := v[:0:0]
	for _, x := range v {
		if x != "" && !seen[x] {
			seen[x] = true
			out = append(out, x)
		}
	}
	return out
}
