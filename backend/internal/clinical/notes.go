package clinical

import (
	"context"
	"errors"
	"fmt"
	"net/netip"
	"regexp"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/notify"
	"github.com/navid/backend/internal/realtime"
)

// Note is the SOAP note for a consult. A draft until signed; then locked.
type Note struct {
	ConsultID    string     `json:"consult_id"`
	Subjective   string     `json:"subjective"`
	Objective    string     `json:"objective"`
	Assessment   string     `json:"assessment"`
	Plan         string     `json:"plan"`
	ICD10        []string   `json:"icd10_codes"`
	Advice       []string   `json:"advice"`
	FollowUp     *string    `json:"follow_up"`
	WarningSigns *string    `json:"warning_signs"`
	AIUsed       bool       `json:"ai_used"`
	Signed       bool       `json:"signed"`
	SignedAt     *time.Time `json:"signed_at"`
	UpdatedAt    *time.Time `json:"updated_at"` // nil: nothing saved yet
}

// NoteInput replaces the whole draft.
type NoteInput struct {
	Subjective   string   `json:"subjective"`
	Objective    string   `json:"objective"`
	Assessment   string   `json:"assessment"`
	Plan         string   `json:"plan"`
	ICD10        []string `json:"icd10_codes"`
	Advice       []string `json:"advice"`
	FollowUp     string   `json:"follow_up"`
	WarningSigns string   `json:"warning_signs"`
	AIUsed       bool     `json:"ai_used"` // the app started from an AI draft
}

const (
	maxNoteField = 10000
	maxListItems = 20
	maxListItem  = 500
)

var (
	icdRE           = regexp.MustCompile(`^[A-Z][0-9]{2}(\.[0-9A-Z]{1,4})?$`)
	errNoteSigned   = e(409, "note_signed", "This note is signed and can't be changed.")
	errNoteNotReady = e(409, "note_not_ready", "Notes can be written once the consult has started.")
	errNotEnded     = e(409, "call_not_ended", "End the call before signing the note.")
	errNoteEmpty    = e(422, "note_incomplete", "Add an assessment and a plan before signing.")
	errBadICD       = e(400, "bad_icd10", "One of the ICD-10 codes doesn't look right (e.g. J06.9).")
	errNoSummary    = e(404, "summary_not_ready", "Your doctor hasn't signed the visit summary yet.")
)

// Notes exist from the start of the call until the consult is done.
func noteAllowed(status string) bool {
	return status == "in_progress" || status == "note_to_sign" || status == "completed"
}

const noteCols = `consult_id, subjective, objective, assessment, plan, icd10_codes, advice, follow_up, warning_signs,
	ai_used, signed_at, updated_at`

func scanNote(row pgx.Row) (*Note, error) {
	var n Note
	err := row.Scan(&n.ConsultID, &n.Subjective, &n.Objective, &n.Assessment, &n.Plan, &n.ICD10, &n.Advice,
		&n.FollowUp, &n.WarningSigns, &n.AIUsed, &n.SignedAt, &n.UpdatedAt)
	if err != nil {
		return nil, err
	}
	n.Signed = n.SignedAt != nil
	for _, t := range []**time.Time{&n.SignedAt, &n.UpdatedAt} {
		if *t != nil {
			u := (*t).UTC()
			*t = &u
		}
	}
	return &n, nil
}

func loadNote(ctx context.Context, q querier, consultID string, lock bool) (*Note, error) {
	sql := `SELECT ` + noteCols + ` FROM consult_notes WHERE consult_id = $1`
	if lock {
		sql += ` FOR UPDATE`
	}
	n, err := scanNote(q.QueryRow(ctx, sql, consultID))
	if errors.Is(err, pgx.ErrNoRows) {
		return &Note{ConsultID: consultID, ICD10: []string{}, Advice: []string{}}, nil
	}
	return n, err
}

// GetNote is the doctor's view of the note (a blank draft if none yet).
func (s *Service) GetNote(ctx context.Context, doctorID, consultID string, ip netip.Addr) (*Note, error) {
	var n *Note
	err := s.tx(ctx, func(tx pgx.Tx) error {
		c, err := s.doctorConsult(ctx, tx, doctorID, consultID, false)
		if err != nil {
			return err
		}
		if !noteAllowed(c.Status) {
			return errNoteNotReady
		}
		if n, err = loadNote(ctx, tx, c.ID, false); err != nil {
			return err
		}
		return logAccess(ctx, tx, doctorID, "doctor", c.PatientID, "chart", "view", "note", c.ID, ip)
	})
	return n, err
}

func cleanList(in []string) ([]string, error) {
	out := []string{}
	for _, v := range in {
		if v = clip(v, maxListItem); v != "" {
			out = append(out, v)
		}
	}
	if len(out) > maxListItems {
		return nil, errBadBody
	}
	return out, nil
}

func (in *NoteInput) clean() (*NoteInput, error) {
	c := NoteInput{
		Subjective: clip(in.Subjective, maxNoteField), Objective: clip(in.Objective, maxNoteField),
		Assessment: clip(in.Assessment, maxNoteField), Plan: clip(in.Plan, maxNoteField),
		FollowUp: clip(in.FollowUp, maxListItem), WarningSigns: clip(in.WarningSigns, maxNoteField), AIUsed: in.AIUsed,
	}
	var err error
	if c.Advice, err = cleanList(in.Advice); err != nil {
		return nil, err
	}
	if c.ICD10, err = cleanList(in.ICD10); err != nil {
		return nil, err
	}
	for i, code := range c.ICD10 {
		code = strings.ToUpper(code)
		if !icdRE.MatchString(code) {
			return nil, errBadICD
		}
		c.ICD10[i] = code
	}
	c.ICD10 = slices.Compact(c.ICD10)
	return &c, nil
}

func ptrText(p *string) string {
	if p == nil {
		return ""
	}
	return *p
}

func orNil(v string) *string {
	if v == "" {
		return nil
	}
	return &v
}

// SaveNote stores the draft. Every changed field is written to the edit log,
// so what the AI drafted and what the doctor changed can be told apart.
func (s *Service) SaveNote(ctx context.Context, doctorID, consultID string, in NoteInput, ip netip.Addr) (*Note, error) {
	clean, err := in.clean()
	if err != nil {
		return nil, err
	}
	var out *Note
	err = s.tx(ctx, func(tx pgx.Tx) error {
		c, err := s.doctorConsult(ctx, tx, doctorID, consultID, true)
		if err != nil {
			return err
		}
		if !noteAllowed(c.Status) {
			return errNoteNotReady
		}
		old, err := loadNote(ctx, tx, c.ID, true)
		if err != nil {
			return err
		}
		if old.Signed {
			return errNoteSigned
		}
		if _, err := tx.Exec(ctx, `
			INSERT INTO consult_notes (consult_id, subjective, objective, assessment, plan, icd10_codes, advice,
			                           follow_up, warning_signs, ai_used)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
			ON CONFLICT (consult_id) DO UPDATE SET subjective = $2, objective = $3, assessment = $4, plan = $5,
			  icd10_codes = $6, advice = $7, follow_up = $8, warning_signs = $9, ai_used = consult_notes.ai_used OR $10`,
			c.ID, clean.Subjective, clean.Objective, clean.Assessment, clean.Plan, clean.ICD10, clean.Advice,
			orNil(clean.FollowUp), orNil(clean.WarningSigns), clean.AIUsed); err != nil {
			return err
		}
		changes := [][3]string{
			{"subjective", old.Subjective, clean.Subjective},
			{"objective", old.Objective, clean.Objective},
			{"assessment", old.Assessment, clean.Assessment},
			{"plan", old.Plan, clean.Plan},
			{"icd10_codes", strings.Join(old.ICD10, ", "), strings.Join(clean.ICD10, ", ")},
			{"advice", strings.Join(old.Advice, "\n"), strings.Join(clean.Advice, "\n")},
			{"follow_up", ptrText(old.FollowUp), clean.FollowUp},
			{"warning_signs", ptrText(old.WarningSigns), clean.WarningSigns},
		}
		changed := false
		for _, ch := range changes {
			if ch[1] == ch[2] {
				continue
			}
			changed = true
			if _, err := tx.Exec(ctx, `INSERT INTO consult_note_edits (consult_id, edited_by, field, before, after, at)
				VALUES ($1, $2, $3, $4, $5, $6)`, c.ID, doctorID, ch[0], ch[1], ch[2], s.now()); err != nil {
				return err
			}
		}
		if changed {
			if err := logAccess(ctx, tx, doctorID, "doctor", c.PatientID, "chart", "change", "note", c.ID, ip); err != nil {
				return err
			}
		}
		out, err = loadNote(ctx, tx, c.ID, false)
		return err
	})
	return out, err
}

// SignNote locks the note after the call. The consult is then complete and
// the patient can read the visit summary.
func (s *Service) SignNote(ctx context.Context, doctorID, consultID string, ip netip.Addr) (*Note, error) {
	var out *Note
	err := s.tx(ctx, func(tx pgx.Tx) error {
		c, err := s.doctorConsult(ctx, tx, doctorID, consultID, true)
		if err != nil {
			return err
		}
		old, err := loadNote(ctx, tx, c.ID, true)
		if err != nil {
			return err
		}
		if old.Signed {
			return errNoteSigned
		}
		switch c.Status {
		case "note_to_sign":
		case "in_progress":
			return errNotEnded
		default:
			return errNoteNotReady
		}
		if old.UpdatedAt == nil || old.Assessment == "" || old.Plan == "" {
			return errNoteEmpty
		}
		if _, err := tx.Exec(ctx, `UPDATE consult_notes SET signed_by = $2, signed_at = $3 WHERE consult_id = $1`,
			c.ID, doctorID, s.now()); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE consults SET status = 'completed' WHERE id = $1`, c.ID); err != nil {
			return err
		}
		if err := logAccess(ctx, tx, doctorID, "doctor", c.PatientID, "chart", "decision", "note", c.ID, ip); err != nil {
			return err
		}
		if err := realtime.Publish(ctx, tx, c.everyone(), realtime.ConsultStatus,
			map[string]string{"consult_id": c.ID, "status": "completed"}); err != nil {
			return err
		}
		if err := realtime.Publish(ctx, tx, c.patientSide(), realtime.NoteSigned, map[string]string{"consult_id": c.ID}); err != nil {
			return err
		}
		if err := realtime.Publish(ctx, tx, []string{doctorID}, realtime.QueueUpdated, map[string]string{"consult_id": c.ID}); err != nil {
			return err
		}
		doctor := c.DoctorTitle + " " + c.DoctorName
		for _, u := range uniq(c.patientSide()) {
			// No health details in alerts: lock screens and SMS aren't private.
			if _, err := notify.Add(ctx, tx, u, notify.Notice{
				Kind:      notify.KindConsult,
				Title:     "Your visit summary is ready",
				Body:      doctor + " has signed it. Tap to read your advice and any prescription.",
				SMS:       fmt.Sprintf("Navid: %s has signed your visit summary. Open the Navid app to read it.", doctor),
				Route:     "/consult/" + c.ID + "/summary",
				Data:      map[string]string{"consult_id": c.ID},
				DedupeKey: "consult:" + c.ID + ":signed",
			}); err != nil {
				return err
			}
		}
		out, err = loadNote(ctx, tx, c.ID, false)
		return err
	})
	return out, err
}

// NoteEdit is one line of the edit history.
type NoteEdit struct {
	Field  string    `json:"field"`
	Before string    `json:"before"`
	After  string    `json:"after"`
	At     time.Time `json:"at"`
}

// NoteHistory lists the edits, oldest first.
func (s *Service) NoteHistory(ctx context.Context, doctorID, consultID string) ([]NoteEdit, error) {
	if _, err := s.doctorConsult(ctx, s.db, doctorID, consultID, false); err != nil {
		return nil, err
	}
	rows, err := s.db.Query(ctx, `SELECT field, coalesce(before, ''), coalesce(after, ''), at FROM consult_note_edits
		WHERE consult_id = $1 ORDER BY id`, consultID)
	if err != nil {
		return nil, err
	}
	out, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (NoteEdit, error) {
		var ed NoteEdit
		err := r.Scan(&ed.Field, &ed.Before, &ed.After, &ed.At)
		ed.At = ed.At.UTC()
		return ed, err
	})
	if out == nil {
		out = []NoteEdit{}
	}
	return out, err
}
