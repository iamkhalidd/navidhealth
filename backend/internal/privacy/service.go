// Package privacy is what the patient controls about their data: who opened
// their record (the access log), downloading a copy (PDF or FHIR), and
// deleting the account with a 30-day undo.
package privacy

import (
	"context"
	"errors"
	"net/http"
	"net/netip"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/navid/backend/internal/auth"
	"github.com/navid/backend/internal/platform/httpx"
	"github.com/navid/backend/internal/platform/storage"
)

// Codes sends and checks the SMS code that confirms a deletion (the auth service).
type Codes interface {
	SendDeleteCode(ctx context.Context, userID string) (*auth.CodeSent, error)
	CheckDeleteCode(ctx context.Context, userID, code string) error
}

type Service struct {
	db    *pgxpool.Pool
	store storage.Store
	codes Codes
	now   func() time.Time
}

func New(db *pgxpool.Pool, store storage.Store, codes Codes, now func() time.Time) *Service {
	if now == nil {
		now = time.Now
	}
	return &Service{db: db, store: store, codes: codes, now: now}
}

type querier interface {
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
}

func (s *Service) tx(ctx context.Context, fn func(pgx.Tx) error) error {
	return pgx.BeginFunc(ctx, s.db, fn)
}

func e(status int, code, msg string) *httpx.Error { return httpx.NewError(status, code, msg) }

func bad(code, msg string) *httpx.Error { return e(http.StatusBadRequest, code, msg) }

var (
	errPatient  = e(http.StatusNotFound, "patient_not_found", "We couldn't find that person on your account.")
	errNotFound = e(http.StatusNotFound, "not_found", "We couldn't find that.")
	uuidRE      = regexp.MustCompile(`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$`)
)

// ownRecord picks the record a privacy request is about: the user's own, or a
// child on their account (a family member with no login of their own). Adults
// a user helps with booking keep their access log and exports to themselves.
func ownRecord(ctx context.Context, q querier, userID, patientID string) (string, error) {
	if patientID == "" {
		var id string
		err := q.QueryRow(ctx, `SELECT id FROM patients WHERE user_id = $1 AND closed_at IS NULL`, userID).Scan(&id)
		if errors.Is(err, pgx.ErrNoRows) {
			return "", errPatient
		}
		return id, err
	}
	if !uuidRE.MatchString(patientID) {
		return "", errPatient
	}
	var ok bool
	err := q.QueryRow(ctx, `SELECT EXISTS (
		SELECT 1 FROM patient_guardians g
		JOIN patients me ON me.id = g.guardian_id
		JOIN patients c ON c.id = g.patient_id
		WHERE me.user_id = $1 AND g.patient_id = $2 AND g.revoked_at IS NULL
		  AND c.user_id IS NULL AND c.closed_at IS NULL)`, userID, patientID).Scan(&ok)
	if err != nil {
		return "", err
	}
	if !ok {
		return "", errPatient
	}
	return strings.ToLower(patientID), nil
}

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
	l, err := time.LoadLocation("Africa/Lagos")
	if err != nil {
		return time.FixedZone("WAT", 3600)
	}
	return l
}()
