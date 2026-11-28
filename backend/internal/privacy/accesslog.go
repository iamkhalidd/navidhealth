package privacy

import (
	"context"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

// Entry is one line of "who opened my records".
type Entry struct {
	ID     int64     `json:"id"`
	At     time.Time `json:"at"`
	Who    string    `json:"who"`    // Dr. Ngozi Okafor, HealthPlus Pharmacy, Navid support, You
	Role   string    `json:"role"`   // doctor, pharmacist, lab, admin, patient
	Detail string    `json:"detail"` // the doctor's specialty or the partner's area
	What   string    `json:"what"`   // plain words: "Opened your health record"
	Action string    `json:"action"` // view, change, emergency, export, decision
	Record string    `json:"record"` // chart, note, prescription, lab_result...
	Reason *string   `json:"reason"` // given for emergency access
	You    bool      `json:"is_you"` // the signed-in user did it
}

type EntryPage struct {
	Entries []Entry `json:"entries"`
	Next    string  `json:"next"` // pass as ?before= for older entries; empty at the end
}

const pageSize = 50

// AccessLog lists who opened or changed a patient's record, newest first.
func (s *Service) AccessLog(ctx context.Context, userID, patientID, before string) (*EntryPage, error) {
	pid, err := ownRecord(ctx, s.db, userID, patientID)
	if err != nil {
		return nil, err
	}
	var cursor int64 = 1 << 62
	if before != "" {
		if cursor, err = strconv.ParseInt(before, 10, 64); err != nil || cursor < 1 {
			return nil, bad("bad_cursor", "That page link isn't right. Start from the top.")
		}
	}
	list, err := entries(ctx, s.db, pid, userID, cursor, pageSize+1)
	if err != nil {
		return nil, err
	}
	out := &EntryPage{Entries: list}
	if len(list) > pageSize {
		out.Entries = list[:pageSize]
		out.Next = strconv.FormatInt(list[pageSize-1].ID, 10)
	}
	return out, nil
}

// entries reads access log lines for a patient, newest first, below cursor.
func entries(ctx context.Context, q querier, pid, userID string, cursor int64, limit int) ([]Entry, error) {
	rows, err := q.Query(ctx, `
		SELECT a.id, a.at, a.actor_id = $3, a.actor_role::text, a.action::text, a.record_type, a.reason,
		       CASE
		         WHEN d.user_id IS NOT NULL THEN d.title || ' ' || d.full_name
		         WHEN pr.id IS NOT NULL THEN pr.name
		         WHEN a.actor_role = 'admin' THEN 'Navid support'
		         WHEN ap.id IS NOT NULL THEN nullif(ap.full_name, '')
		       END,
		       coalesce(d.specialty, pr.area, '')
		FROM access_log a
		LEFT JOIN doctors d ON d.user_id = a.actor_id
		LEFT JOIN LATERAL (SELECT p.id, p.name, p.area FROM partner_staff ps JOIN partners p ON p.id = ps.partner_id
		                   WHERE ps.user_id = a.actor_id LIMIT 1) pr ON true
		LEFT JOIN patients ap ON ap.user_id = a.actor_id
		WHERE a.patient_id = $1 AND a.id < $2
		ORDER BY a.id DESC LIMIT $4`, pid, cursor, userID, limit)
	if err != nil {
		return nil, err
	}
	list, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (Entry, error) {
		var x Entry
		var who *string
		err := r.Scan(&x.ID, &x.At, &x.You, &x.Role, &x.Action, &x.Record, &x.Reason, &who, &x.Detail)
		x.At = x.At.UTC()
		switch {
		case x.You:
			x.Who = "You"
		case who != nil:
			x.Who = *who
		default:
			x.Who = map[string]string{"doctor": "A doctor", "pharmacist": "A pharmacy", "lab": "A lab", "patient": "A family member"}[x.Role]
		}
		x.What = describe(x.Action, x.Record)
		return x, err
	})
	return list, err
}

// describe says what happened in plain words.
func describe(action, record string) string {
	switch action + ":" + record {
	case "view:chart":
		return "Opened your health record"
	case "view:note":
		return "Read a visit note"
	case "change:note":
		return "Wrote in a visit note"
	case "decision:note":
		return "Signed a visit note"
	case "view:messages":
		return "Read your messages"
	case "change:allergy":
		return "Added an allergy"
	case "change:condition":
		return "Added a health condition"
	case "change:prescription":
		return "Wrote a prescription"
	case "view:prescription":
		return "Checked a prescription"
	case "decision:escalation":
		return "Referred you for in-person care"
	case "change:lab_order":
		return "Ordered lab tests"
	case "view:lab_order":
		return "Looked up a lab order"
	case "change:lab_result":
		return "Sent lab results"
	case "decision:lab_result":
		return "Reviewed a lab result"
	case "export:export":
		return "Downloaded a copy of the record"
	}
	switch action {
	case "emergency":
		return "Opened the record in an emergency"
	case "view":
		return "Looked at the record"
	case "change":
		return "Changed the record"
	case "decision":
		return "Made a decision on the record"
	case "export":
		return "Exported the record"
	}
	return "Used the record"
}

// AuditItem is one line of a doctor's own chart-access history.
type AuditItem struct {
	ID        int64     `json:"id"`
	At        time.Time `json:"at"`
	PatientID string    `json:"patient_id"`
	Patient   string    `json:"patient"`
	NavidID   string    `json:"navid_id"`
	What      string    `json:"what"`
	Action    string    `json:"action"`
	Record    string    `json:"record"`
}

type AuditPage struct {
	Items []AuditItem `json:"items"`
	Next  string      `json:"next"`
}

// DoctorAudit lists the records a clinician opened or changed, newest first.
func (s *Service) DoctorAudit(ctx context.Context, userID, before string) (*AuditPage, error) {
	var cursor int64 = 1 << 62
	if before != "" {
		var err error
		if cursor, err = strconv.ParseInt(before, 10, 64); err != nil || cursor < 1 {
			return nil, bad("bad_cursor", "That page link isn't right. Start from the top.")
		}
	}
	rows, err := s.db.Query(ctx, `
		SELECT a.id, a.at, p.id, p.full_name, p.navid_id, a.action::text, a.record_type
		FROM access_log a JOIN patients p ON p.id = a.patient_id
		WHERE a.actor_id = $1 AND a.id < $2
		ORDER BY a.id DESC LIMIT $3`, userID, cursor, pageSize+1)
	if err != nil {
		return nil, err
	}
	list, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (AuditItem, error) {
		var x AuditItem
		err := r.Scan(&x.ID, &x.At, &x.PatientID, &x.Patient, &x.NavidID, &x.Action, &x.Record)
		x.At = x.At.UTC()
		x.What = strings.NewReplacer("your ", "the ", "you ", "the patient ").Replace(describe(x.Action, x.Record))
		return x, err
	})
	if err != nil {
		return nil, err
	}
	out := &AuditPage{Items: list}
	if len(list) > pageSize {
		out.Items = list[:pageSize]
		out.Next = strconv.FormatInt(list[pageSize-1].ID, 10)
	}
	return out, nil
}
