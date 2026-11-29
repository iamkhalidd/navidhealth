package admin

import (
	"context"
	"encoding/csv"
	"io"
	"net/netip"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5"
)

type AuditEntry struct {
	ID         int64     `json:"id"`
	At         time.Time `json:"at"`
	ActorID    string    `json:"actor_id"`
	Actor      string    `json:"actor"` // "Dr. Ngozi Okafor", "HealthPlus Pharmacy", "Funke Adebayo"
	Role       string    `json:"actor_role"`
	Area       string    `json:"area"`
	Action     string    `json:"action"`
	RecordType string    `json:"record_type"`
	RecordID   *string   `json:"record_id"`
	NavidID    *string   `json:"navid_id"` // the patient, when there is one
	Reason     *string   `json:"reason"`
	IP         *string   `json:"ip"`
}

type AuditPage struct {
	Entries []AuditEntry `json:"entries"`
	Next    string       `json:"next"`
}

type AuditFilter struct {
	Before    string // cursor: an entry id
	ActorID   string
	PatientID string // a patient id or a Navid ID (NV-...)
	Area      string
	Action    string
	From, To  string // RFC 3339 or YYYY-MM-DD (Lagos)
}

const auditPage = 100

// CSVLimit is the most rows one CSV export holds.
const CSVLimit = 50_000

type auditQuery struct {
	cursor       int64
	actor, pid   *string
	area, action *string
	from, to     *time.Time
}

func parseAudit(f AuditFilter) (*auditQuery, error) {
	q := &auditQuery{cursor: 1 << 62}
	if f.Before != "" {
		c, err := strconv.ParseInt(f.Before, 10, 64)
		if err != nil || c < 1 {
			return nil, bad("bad_cursor", "That page link isn't right. Start from the top.")
		}
		q.cursor = c
	}
	if f.ActorID != "" {
		if !isUUID(f.ActorID) {
			return nil, bad("bad_actor", "That user id isn't right.")
		}
		q.actor = &f.ActorID
	}
	if f.PatientID != "" {
		q.pid = &f.PatientID
	}
	if f.Area != "" {
		switch f.Area {
		case "chart", "application", "support", "partner", "audit_log", "payment", "staff", "account":
		default:
			return nil, bad("bad_area", "That isn't an access log area.")
		}
		q.area = &f.Area
	}
	if f.Action != "" {
		switch f.Action {
		case "view", "change", "emergency", "export", "decision":
		default:
			return nil, bad("bad_action", "That isn't an access log action.")
		}
		q.action = &f.Action
	}
	var err error
	if q.from, err = parseDay(f.From, false); err != nil {
		return nil, err
	}
	if q.to, err = parseDay(f.To, true); err != nil {
		return nil, err
	}
	return q, nil
}

// parseDay reads a time or a Lagos date. A date used as the end means the end of that day.
func parseDay(v string, end bool) (*time.Time, error) {
	if v == "" {
		return nil, nil
	}
	if t, err := time.Parse(time.RFC3339, v); err == nil {
		return &t, nil
	}
	t, err := time.ParseInLocation("2006-01-02", v, lagos)
	if err != nil {
		return nil, bad("bad_date", "Use a date like 2026-11-27.")
	}
	if end {
		t = t.AddDate(0, 0, 1)
	}
	return &t, nil
}

func (s *Service) auditRows(ctx context.Context, q *auditQuery, limit int) (pgx.Rows, error) {
	return s.db.Query(ctx, `
		SELECT a.id, a.at, a.actor_id, a.actor_role::text, a.area::text, a.action::text, a.record_type, a.record_id::text,
		       p.navid_id, a.reason, host(a.ip),
		       CASE
		         WHEN d.user_id IS NOT NULL THEN d.title || ' ' || d.full_name
		         WHEN pr.name IS NOT NULL THEN pr.name
		         WHEN nullif(u.display_name, '') IS NOT NULL THEN u.display_name
		         WHEN ap.id IS NOT NULL AND nullif(ap.full_name, '') IS NOT NULL THEN ap.full_name
		         ELSE coalesce(u.email::text, u.role::text)
		       END
		FROM access_log a
		JOIN users u ON u.id = a.actor_id
		LEFT JOIN patients p ON p.id = a.patient_id
		LEFT JOIN doctors d ON d.user_id = a.actor_id
		LEFT JOIN LATERAL (SELECT pa.name FROM partner_staff ps JOIN partners pa ON pa.id = ps.partner_id
		                   WHERE ps.user_id = a.actor_id LIMIT 1) pr ON true
		LEFT JOIN patients ap ON ap.user_id = a.actor_id
		WHERE a.id < $1
		  AND ($2::uuid IS NULL OR a.actor_id = $2)
		  AND ($3::text IS NULL OR p.id::text = $3 OR upper(p.navid_id) = upper($3))
		  AND ($4::text IS NULL OR a.area::text = $4)
		  AND ($5::text IS NULL OR a.action::text = $5)
		  AND ($6::timestamptz IS NULL OR a.at >= $6)
		  AND ($7::timestamptz IS NULL OR a.at < $7)
		ORDER BY a.id DESC LIMIT $8`,
		q.cursor, q.actor, q.pid, q.area, q.action, q.from, q.to, limit)
}

func scanAudit(r pgx.Row) (AuditEntry, error) {
	var x AuditEntry
	err := r.Scan(&x.ID, &x.At, &x.ActorID, &x.Role, &x.Area, &x.Action, &x.RecordType, &x.RecordID, &x.NavidID, &x.Reason, &x.IP, &x.Actor)
	x.At = x.At.UTC()
	return x, err
}

// Audit reads the whole access log, newest first, and logs that it was read.
func (s *Service) Audit(ctx context.Context, adminID string, f AuditFilter, ip netip.Addr) (*AuditPage, error) {
	q, err := parseAudit(f)
	if err != nil {
		return nil, err
	}
	rows, err := s.auditRows(ctx, q, auditPage+1)
	if err != nil {
		return nil, err
	}
	list, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (AuditEntry, error) { return scanAudit(r) })
	if err != nil {
		return nil, err
	}
	out := &AuditPage{Entries: list}
	if len(list) > auditPage {
		out.Entries = list[:auditPage]
		out.Next = strconv.FormatInt(list[auditPage-1].ID, 10)
	}
	if f.Before == "" {
		// Log the first page only, so paging through doesn't flood the log.
		if err := logAccess(ctx, s.db, adminID, "", "audit_log", "view", "access_log", "", ip, ""); err != nil {
			return nil, err
		}
	}
	return out, nil
}

// AuditCSV writes the filtered access log as CSV (up to CSVLimit rows) and
// logs the export. It returns the number of rows written.
func (s *Service) AuditCSV(ctx context.Context, adminID string, f AuditFilter, ip netip.Addr, w io.Writer) (int, error) {
	q, err := parseAudit(f)
	if err != nil {
		return 0, err
	}
	// Log first: an export that fails halfway still counts as an export.
	if err := logAccess(ctx, s.db, adminID, "", "audit_log", "export", "access_log", "", ip, ""); err != nil {
		return 0, err
	}
	rows, err := s.auditRows(ctx, q, CSVLimit)
	if err != nil {
		return 0, err
	}
	defer rows.Close()
	cw := csv.NewWriter(w)
	_ = cw.Write([]string{"id", "at", "actor", "actor_role", "actor_id", "area", "action", "record_type", "record_id", "navid_id", "reason", "ip"})
	n := 0
	for rows.Next() {
		x, err := scanAudit(rows)
		if err != nil {
			return n, err
		}
		if err := cw.Write([]string{strconv.FormatInt(x.ID, 10), x.At.Format(time.RFC3339), safeCell(x.Actor), x.Role, x.ActorID,
			x.Area, x.Action, x.RecordType, deref(x.RecordID), deref(x.NavidID), safeCell(deref(x.Reason)), deref(x.IP)}); err != nil {
			return n, err
		}
		n++
	}
	cw.Flush()
	if err := cw.Error(); err != nil {
		return n, err
	}
	return n, rows.Err()
}

// safeCell stops a spreadsheet from running a cell as a formula.
func safeCell(v string) string {
	if v != "" && (v[0] == '=' || v[0] == '+' || v[0] == '-' || v[0] == '@' || v[0] == '\t' || v[0] == '\r') {
		return "'" + v
	}
	return v
}
