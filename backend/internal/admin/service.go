// Package admin is the operations console: doctor approvals, partner
// pharmacies and labs, support tickets, refunds, the overview numbers and
// the full access log. Every route needs the admin role and an
// authenticator app (TOTP); every decision is written to the access log.
package admin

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

	"github.com/navid/backend/internal/platform/httpx"
)

type Service struct {
	db  *pgxpool.Pool
	now func() time.Time
}

func New(db *pgxpool.Pool, now func() time.Time) *Service {
	if now == nil {
		now = time.Now
	}
	return &Service{db: db, now: now}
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

func conflict(code, msg string) *httpx.Error { return e(http.StatusConflict, code, msg) }

var (
	errNotFound = e(http.StatusNotFound, "not_found", "We couldn't find that.")
	errNoTOTP   = e(http.StatusForbidden, "totp_required", "Set up an authenticator app before using admin tools.")
	uuidRE      = regexp.MustCompile(`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$`)
)

func isUUID(s string) bool { return uuidRE.MatchString(s) }

// lagos is Nigeria's time (WAT, no daylight saving): "today" starts at midnight there.
var lagos = time.FixedZone("WAT", 60*60)

// hasTOTP reports whether an admin can use the console: active, with an
// authenticator app on. An admin signed in by SMS can still set one up at
// /me/totp, then use the console.
// It returns the admin's role.
func (s *Service) hasTOTP(ctx context.Context, userID string) (string, error) {
	var role string
	err := s.db.QueryRow(ctx, `SELECT coalesce(admin_role, '') FROM users WHERE id = $1 AND role = 'admin'
		AND status = 'active' AND totp_enabled_at IS NOT NULL`, userID).Scan(&role)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", errNoTOTP
	}
	return role, err
}

// logAccess writes one line to the access log. patientID may be empty.
func logAccess(ctx context.Context, q querier, adminID, patientID, area, action, recordType, recordID string, ip netip.Addr, reason string) error {
	var pid, rid, why *string
	if patientID != "" {
		pid = &patientID
	}
	if recordID != "" {
		rid = &recordID
	}
	if reason != "" {
		why = &reason
	}
	var addr *netip.Addr
	if ip.IsValid() {
		addr = &ip
	}
	_, err := q.Exec(ctx, `
		INSERT INTO access_log (actor_id, actor_role, patient_id, area, action, record_type, record_id, reason, ip)
		VALUES ($1, 'admin', $2, $3, $4, $5, $6, $7, $8)`, adminID, pid, area, action, recordType, rid, why, addr)
	return err
}

// adminName is how a decision is signed: the admin's name, else their email.
func adminName(ctx context.Context, q querier, id string) (string, error) {
	var n string
	err := q.QueryRow(ctx, `SELECT coalesce(nullif(display_name, ''), email::text, 'Navid admin') FROM users WHERE id = $1`, id).Scan(&n)
	return n, err
}

func clean(s string, max int) string {
	s = strings.TrimSpace(s)
	if r := []rune(s); len(r) > max {
		s = string(r[:max])
	}
	return s
}

// maskPhone keeps the country code, the first three digits and the last four.
func maskPhone(p *string) string {
	if p == nil {
		return ""
	}
	v := *p
	if len(v) < 11 || !strings.HasPrefix(v, "+234") {
		if len(v) > 4 {
			return "••• " + v[len(v)-4:]
		}
		return "•••"
	}
	return "+234 " + v[4:7] + " ••• " + v[len(v)-4:]
}

func notFound(err error) error {
	if errors.Is(err, pgx.ErrNoRows) {
		return errNotFound
	}
	return err
}
