package admin

import (
	"context"
	"encoding/json"
	"fmt"
	"net/netip"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/notify"
)

// Checks is what Navid confirms before a doctor can see patients. Approve
// needs every one to pass.
var Checks = []Check{
	{"mdcn_register", "Name and number match the MDCN register"},
	{"licence_in_date", "Annual practising licence is in date"},
	{"id_matches_selfie", "ID photo matches the selfie video"},
	{"indemnity", "Medical indemnity cover uploaded"},
	{"no_sanctions", "No sanctions on the MDCN list"},
}

type Check struct {
	Key   string `json:"key"`
	Label string `json:"label"`
}

// FirstMonth is how long, from the first approval ever, each new doctor
// needs two admins to approve.
const FirstMonth = 30 * 24 * time.Hour

type Applicant struct {
	ID          string          `json:"id"`
	Name        string          `json:"name"` // "Dr. Chiamaka Eze"
	Specialty   string          `json:"specialty"`
	Folio       string          `json:"folio_number"`
	Years       int             `json:"years"`
	Status      string          `json:"status"` // applied, more_info
	AppliedAt   time.Time       `json:"applied_at"`
	Checks      map[string]bool `json:"checks"`      // from the last review; empty before one
	LastReason  *string         `json:"last_reason"` // what was asked for last
	Approvals   int             `json:"approvals"`   // approvals so far in this round
	Needs       int             `json:"approvals_needed"`
	YouApproved bool            `json:"you_approved"`
}

type ApplicantList struct {
	Checks     []Check     `json:"checks"`
	Applicants []Applicant `json:"applicants"`
}

// needsTwo reports whether approvals still need two admins (the first month).
func (s *Service) needsTwo(ctx context.Context, q querier) (bool, error) {
	var first *time.Time
	if err := q.QueryRow(ctx, `SELECT min(created_at) FROM doctor_reviews WHERE decision = 'approved'`).Scan(&first); err != nil {
		return false, err
	}
	return first == nil || s.now().Before(first.Add(FirstMonth)), nil
}

// roundStart is when the current review round began: approvals count only
// after the last time an admin asked for more or rejected.
const roundApprovals = `
	SELECT count(*), coalesce(bool_or(r.admin_id = $2), false)
	FROM doctor_reviews r
	WHERE r.doctor_id = $1 AND r.decision = 'approved'
	  AND r.created_at > coalesce((SELECT max(x.created_at) FROM doctor_reviews x
	                               WHERE x.doctor_id = $1 AND x.decision <> 'approved'), '-infinity')`

// Applicants lists doctors waiting for a decision, oldest first.
func (s *Service) Applicants(ctx context.Context, adminID string) (*ApplicantList, error) {
	two, err := s.needsTwo(ctx, s.db)
	if err != nil {
		return nil, err
	}
	need := 1
	if two {
		need = 2
	}
	rows, err := s.db.Query(ctx, `
		SELECT d.user_id, d.title || ' ' || d.full_name, d.specialty, d.folio_number, d.years, d.status::text, d.created_at,
		       last.checks, last.reason, rnd.n, rnd.mine
		FROM doctors d
		LEFT JOIN LATERAL (SELECT r.checks, r.reason FROM doctor_reviews r WHERE r.doctor_id = d.user_id
		                   ORDER BY r.created_at DESC LIMIT 1) last ON true
		LEFT JOIN LATERAL (`+lateralRound+`) rnd ON true
		WHERE d.status IN ('applied', 'more_info')
		ORDER BY d.created_at LIMIT 200`, adminID)
	if err != nil {
		return nil, err
	}
	list, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (Applicant, error) {
		var a Applicant
		var checks []byte
		if err := r.Scan(&a.ID, &a.Name, &a.Specialty, &a.Folio, &a.Years, &a.Status, &a.AppliedAt,
			&checks, &a.LastReason, &a.Approvals, &a.YouApproved); err != nil {
			return a, err
		}
		a.Checks = map[string]bool{}
		if checks != nil {
			_ = json.Unmarshal(checks, &a.Checks)
		}
		a.AppliedAt = a.AppliedAt.UTC()
		a.Needs = need
		return a, nil
	})
	if err != nil {
		return nil, err
	}
	return &ApplicantList{Checks: Checks, Applicants: list}, nil
}

// lateralRound is roundApprovals for a LATERAL join on d and $1 = the admin.
const lateralRound = `
	SELECT count(*) AS n, coalesce(bool_or(r.admin_id = $1), false) AS mine
	FROM doctor_reviews r
	WHERE r.doctor_id = d.user_id AND r.decision = 'approved'
	  AND r.created_at > coalesce((SELECT max(x.created_at) FROM doctor_reviews x
	                               WHERE x.doctor_id = d.user_id AND x.decision <> 'approved'), '-infinity')`

type ReviewInput struct {
	Decision string          `json:"decision"` // approved, asked_more, rejected
	Checks   map[string]bool `json:"checks"`
	Reason   string          `json:"reason"`
}

type ReviewResult struct {
	Status    string `json:"status"`    // the doctor's status after this
	Approvals int    `json:"approvals"` // in this round, counting this one
	Needs     int    `json:"approvals_needed"`
	Message   string `json:"message"`
}

// Review records an admin's decision on an application.
func (s *Service) Review(ctx context.Context, adminID, doctorID string, in ReviewInput, ip netip.Addr) (*ReviewResult, error) {
	if !isUUID(doctorID) {
		return nil, errNotFound
	}
	switch in.Decision {
	case "approved", "asked_more", "rejected":
	default:
		return nil, bad("bad_decision", "Choose approve, ask for more, or reject.")
	}
	reason := clean(in.Reason, 500)
	if in.Decision != "approved" && reason == "" {
		return nil, bad("reason_required", "Say what's missing or why, so the doctor knows.")
	}
	checks := map[string]bool{}
	for _, c := range Checks {
		v, ok := in.Checks[c.Key]
		if !ok {
			return nil, bad("checks_required", "Mark every check before deciding.")
		}
		checks[c.Key] = v
	}
	if len(in.Checks) != len(Checks) {
		return nil, bad("bad_check", "One of those checks isn't on the list.")
	}
	if in.Decision == "approved" {
		for _, c := range Checks {
			if !checks[c.Key] {
				return nil, conflict("checks_not_passed", "Every check has to pass before approving: "+c.Label+".")
			}
		}
		reason = "" // approve carries no reason
	}
	raw, _ := json.Marshal(checks)

	var out ReviewResult
	var notice *notify.Notice
	var userID string
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var status string
		err := tx.QueryRow(ctx, `SELECT user_id, status::text FROM doctors WHERE user_id = $1 FOR UPDATE`, doctorID).Scan(&userID, &status)
		if err != nil {
			return notFound(err)
		}
		if status != "applied" && status != "more_info" {
			return conflict("not_waiting", "This application has already been decided.")
		}
		now := s.now()
		two, err := s.needsTwo(ctx, tx)
		if err != nil {
			return err
		}
		out.Needs = 1
		if two {
			out.Needs = 2
		}
		var n int
		var mine bool
		if err := tx.QueryRow(ctx, roundApprovals, doctorID, adminID).Scan(&n, &mine); err != nil {
			return err
		}
		if in.Decision == "approved" && mine {
			return conflict("already_approved", "You've approved this one. A second admin needs to approve it too.")
		}
		var why *string
		if reason != "" {
			why = &reason
		}
		if _, err := tx.Exec(ctx, `INSERT INTO doctor_reviews (doctor_id, admin_id, decision, checks, reason, created_at)
			VALUES ($1, $2, $3, $4, $5, $6)`, doctorID, adminID, in.Decision, raw, why, now); err != nil {
			return err
		}
		name, err := adminName(ctx, tx, adminID)
		if err != nil {
			return err
		}
		switch in.Decision {
		case "approved":
			out.Approvals = n + 1
			if out.Approvals < out.Needs {
				out.Status = status
				out.Message = fmt.Sprintf("Approved by %s. A second admin needs to approve it too.", name)
				break
			}
			out.Status = "approved"
			if _, err := tx.Exec(ctx, `UPDATE doctors SET status = 'approved', approved_at = $2 WHERE user_id = $1`, doctorID, now); err != nil {
				return err
			}
			if _, err := tx.Exec(ctx, `UPDATE users SET status = 'active' WHERE id = $1 AND status = 'pending'`, doctorID); err != nil {
				return err
			}
			out.Message = fmt.Sprintf("Approved. The doctor gets an SMS and can sign in. Logged as %s.", name)
			notice = &notify.Notice{
				Kind: notify.KindAccount, Title: "You're approved",
				Body:  "Your Navid application is approved. You can sign in and set your hours.",
				Route: "/d/today", DedupeKey: "doctor-approved:" + doctorID,
			}
		case "asked_more":
			out.Status = "more_info"
			if _, err := tx.Exec(ctx, `UPDATE doctors SET status = 'more_info' WHERE user_id = $1`, doctorID); err != nil {
				return err
			}
			out.Message = "Asked for: " + reason + ". The application waits until a new file arrives."
			notice = &notify.Notice{
				Kind: notify.KindAccount, Title: "We need one more thing",
				Body:  "To finish your Navid application, please send: " + reason + ".",
				Route: "/d/signup", DedupeKey: fmt.Sprintf("doctor-more:%s:%d", doctorID, now.Unix()),
			}
		case "rejected":
			out.Status = "rejected"
			if _, err := tx.Exec(ctx, `UPDATE doctors SET status = 'rejected' WHERE user_id = $1`, doctorID); err != nil {
				return err
			}
			out.Message = "Rejected: " + reason + ". The doctor can apply again in 30 days."
			notice = &notify.Notice{
				Kind: notify.KindAccount, Title: "About your application",
				Body:      "We can't approve your Navid application: " + reason + ". You can apply again in 30 days.",
				DedupeKey: fmt.Sprintf("doctor-rejected:%s:%d", doctorID, now.Unix()),
			}
		}
		if notice != nil {
			if _, err := notify.Add(ctx, tx, userID, *notice); err != nil {
				return err
			}
		}
		return logAccess(ctx, tx, adminID, "", "application", "decision", "doctor_application", doctorID, ip, reason)
	})
	if err != nil {
		return nil, err
	}
	return &out, nil
}
