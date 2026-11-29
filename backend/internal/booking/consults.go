package booking

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"regexp"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/navid/backend/internal/payments"
	"github.com/navid/backend/internal/realtime"
)

var uuidRE = regexp.MustCompile(`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$`)

var errBadCursor = e(400, "bad_cursor", "That page link has expired. Please reload the list.")

// ---------- triage ----------

// Triage is the safety check answers. RedFlags holds keys from redFlags;
// Answers is anything else the app asked, passed on to the doctor.
type Triage struct {
	RedFlags []string        `json:"red_flags"`
	Answers  json.RawMessage `json:"answers,omitempty"`
}

type TriageResult struct {
	RedFlag bool     `json:"red_flag"`
	Route   string   `json:"route"` // "emergency" or "book"
	Flagged []string `json:"flagged"`
}

func CheckTriage(t Triage) (*TriageResult, error) {
	r := &TriageResult{Route: "book", Flagged: []string{}}
	for _, f := range t.RedFlags {
		label, ok := redFlags[f]
		if !ok {
			return nil, errUnknownFlag
		}
		r.Flagged = append(r.Flagged, label)
	}
	if len(t.Answers) > 0 && !json.Valid(t.Answers) {
		return nil, errUnknownFlag
	}
	if len(r.Flagged) > 0 {
		r.RedFlag, r.Route = true, "emergency"
	}
	return r, nil
}

// ---------- consult view ----------

type Consult struct {
	ID            string     `json:"id"`
	Status        string     `json:"status"`
	Mode          string     `json:"mode"`
	Start         time.Time  `json:"start"`
	End           time.Time  `json:"end"`
	HoldExpiresAt *time.Time `json:"hold_expires_at"`
	Reason        string     `json:"reason"`
	PriceKobo     int64      `json:"price_kobo"`
	Doctor        struct {
		ID        string `json:"id"`
		FullName  string `json:"full_name"`
		Title     string `json:"title"`
		Specialty string `json:"specialty"`
	} `json:"doctor"`
	Patient struct {
		ID       string `json:"id"`
		FullName string `json:"full_name"`
	} `json:"patient"`
	RescheduledFrom *string    `json:"rescheduled_from"`
	CancelledAt     *time.Time `json:"cancelled_at"`
	Rated           bool       `json:"rated"`
	CanCancel       bool       `json:"can_cancel"`
	CanMove         bool       `json:"can_reschedule"`

	// The live consult (step 5).
	RedFlag          bool       `json:"red_flag"`
	JoinOpensAt      time.Time  `json:"join_opens_at"`
	CanJoin          bool       `json:"can_join"`
	WaitingSince     *time.Time `json:"waiting_since"`
	StartedAt        *time.Time `json:"started_at"`
	EndedAt          *time.Time `json:"ended_at"`
	RecordingAsked   bool       `json:"recording_asked"`
	RecordingAllowed bool       `json:"recording_allowed"`
	RecordingDecided bool       `json:"recording_decided"` // the patient has answered

	bookedBy    string
	patientUser *string
	room        *string
}

const consultSelect = `
	SELECT c.id, c.status::text, c.mode::text, lower(c.during), upper(c.during), c.hold_expires_at,
	       c.reason, c.price_kobo, d.user_id, d.full_name, d.title, d.specialty, p.id, p.full_name,
	       c.rescheduled_from, c.cancelled_at, EXISTS (SELECT 1 FROM ratings r WHERE r.consult_id = c.id),
	       c.booked_by, c.red_flag, c.waiting_since, c.started_at, c.ended_at,
	       c.recording_asked_at IS NOT NULL, c.recording_allowed, c.recording_decided_at IS NOT NULL,
	       p.user_id, c.video_room
	FROM consults c JOIN doctors d ON d.user_id = c.doctor_id JOIN patients p ON p.id = c.patient_id`

func scanConsult(row pgx.Row, now time.Time) (*Consult, error) {
	var c Consult
	err := row.Scan(&c.ID, &c.Status, &c.Mode, &c.Start, &c.End, &c.HoldExpiresAt, &c.Reason, &c.PriceKobo,
		&c.Doctor.ID, &c.Doctor.FullName, &c.Doctor.Title, &c.Doctor.Specialty, &c.Patient.ID, &c.Patient.FullName,
		&c.RescheduledFrom, &c.CancelledAt, &c.Rated, &c.bookedBy, &c.RedFlag, &c.WaitingSince, &c.StartedAt,
		&c.EndedAt, &c.RecordingAsked, &c.RecordingAllowed, &c.RecordingDecided, &c.patientUser, &c.room)
	if err != nil {
		return nil, err
	}
	c.Start, c.End = c.Start.UTC(), c.End.UTC()
	c.JoinOpensAt = c.Start.Add(-joinEarly)
	c.CanJoin = joinable(c.Status) && !now.Before(c.JoinOpensAt) && now.Before(c.End.Add(joinLate))
	for _, t := range []**time.Time{&c.HoldExpiresAt, &c.CancelledAt, &c.WaitingSince, &c.StartedAt, &c.EndedAt} {
		if *t != nil {
			u := (**t).UTC()
			*t = &u
		}
	}
	if c.Status == "held" && c.HoldExpiresAt != nil && !now.Before(*c.HoldExpiresAt) {
		c.Status = "expired" // the sweeper will catch up
	}
	if c.Status != "held" {
		c.HoldExpiresAt = nil
	}
	active := c.Status == "held" || c.Status == "booked"
	c.CanCancel = active && now.Before(c.Start)
	c.CanMove = active && !now.After(c.Start.Add(-freeChangeLead))
	return &c, nil
}

// mine lists the patients a user may book and see consults for: their own
// record and anyone they're a guardian of.
const mine = `
	SELECT p.id FROM patients p WHERE p.user_id = $1
	UNION
	SELECT g.patient_id FROM patient_guardians g JOIN patients me ON me.id = g.guardian_id
	WHERE me.user_id = $1 AND g.revoked_at IS NULL`

// getConsult loads a consult the user booked, is the patient (or guardian)
// for, or is the doctor of.
func (s *Service) getConsult(ctx context.Context, q querier, userID, id string, lock bool) (*Consult, error) {
	if !uuidRE.MatchString(id) {
		return nil, errConsultGone
	}
	sql := consultSelect + `
		WHERE c.id = $2 AND (c.booked_by = $1 OR c.doctor_id = $1 OR c.patient_id IN (` + mine + `))`
	if lock {
		sql += ` FOR UPDATE OF c`
	}
	c, err := scanConsult(q.QueryRow(ctx, sql, userID, id), s.now())
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, errConsultGone
	}
	return c, err
}

func (s *Service) GetConsult(ctx context.Context, userID, id string) (*Consult, error) {
	return s.getConsult(ctx, s.db, userID, id, false)
}

type ConsultPage struct {
	Consults   []*Consult `json:"consults"`
	NextCursor *string    `json:"next_cursor"`
}

// ListConsults shows the user's consults. upcoming: still to happen, soonest
// first. past: everything else, latest first.
func (s *Service) ListConsults(ctx context.Context, userID string, upcoming bool, limit int, cursor string) (*ConsultPage, error) {
	if limit <= 0 || limit > 50 {
		limit = 20
	}
	now := s.now()
	var cStart time.Time
	var cID *string
	if cursor != "" {
		b, err := base64.RawURLEncoding.DecodeString(cursor)
		parts := strings.SplitN(string(b), "_", 2)
		if err != nil || len(parts) != 2 || !uuidRE.MatchString(parts[1]) {
			return nil, errBadCursor
		}
		us, err := strconv.ParseInt(parts[0], 10, 64)
		if err != nil {
			return nil, errBadCursor
		}
		cStart, cID = time.UnixMicro(us).UTC(), &parts[1]
	}
	where, order, cmp := "NOT "+live("$2"), "lower(c.during) DESC, c.id DESC", "<"
	if upcoming {
		where, order, cmp = live("$2"), "lower(c.during), c.id", ">"
	}
	rows, err := s.db.Query(ctx, consultSelect+`
		WHERE (c.booked_by = $1 OR c.patient_id IN (`+mine+`))
		  AND c.status <> 'expired' AND NOT (c.status = 'held' AND c.hold_expires_at <= $2)
		  AND `+where+`
		  AND ($3::uuid IS NULL OR (lower(c.during), c.id) `+cmp+` ($4, $3::uuid))
		ORDER BY `+order+` LIMIT $5`, userID, now, cID, cStart, limit+1)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	page := &ConsultPage{Consults: []*Consult{}}
	for rows.Next() {
		c, err := scanConsult(rows, now)
		if err != nil {
			return nil, err
		}
		page.Consults = append(page.Consults, c)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	if len(page.Consults) > limit {
		page.Consults = page.Consults[:limit]
		last := page.Consults[limit-1]
		c := base64.RawURLEncoding.EncodeToString([]byte(strconv.FormatInt(last.Start.UnixMicro(), 10) + "_" + last.ID))
		page.NextCursor = &c
	}
	return page, nil
}

// ---------- booking ----------

type BookInput struct {
	DoctorID  string    `json:"doctor_id"`
	PatientID string    `json:"patient_id"` // optional: defaults to the user's own record
	Mode      string    `json:"mode"`
	Start     time.Time `json:"start"`
	Reason    string    `json:"reason"`
	Triage    Triage    `json:"triage"`
}

// Book holds a slot for 5 minutes while the patient pays. Asking again for
// the same slot while the hold lasts returns the same consult.
func (s *Service) Book(ctx context.Context, userID string, in BookInput) (*Consult, bool, error) {
	in.Reason = strings.TrimSpace(in.Reason)
	if n := utf8.RuneCountInString(in.Reason); n < 2 || n > 500 {
		return nil, false, errBadReason
	}
	if !modes[in.Mode] {
		return nil, false, errBadMode
	}
	tri, err := CheckTriage(in.Triage)
	if err != nil {
		return nil, false, err
	}
	if tri.RedFlag {
		return nil, false, errRedFlag
	}
	triage, _ := json.Marshal(in.Triage)
	now := s.now()
	start := in.Start.UTC()

	var id string
	created := false
	err = s.tx(ctx, func(tx pgx.Tx) error {
		if err := checkBookingsOpen(ctx, tx); err != nil {
			return err
		}
		patientID, err := s.pickPatient(ctx, tx, userID, in.PatientID)
		if err != nil {
			return err
		}
		var closing bool
		if err := tx.QueryRow(ctx, `SELECT
			EXISTS (SELECT 1 FROM users WHERE id = $1 AND status = 'deletion_pending')
			OR EXISTS (SELECT 1 FROM patients p LEFT JOIN users u ON u.id = p.user_id
			           WHERE p.id = $2 AND (p.closed_at IS NOT NULL OR u.status = 'deletion_pending'))`,
			userID, patientID).Scan(&closing); err != nil {
			return err
		}
		if closing {
			return errAccountClosing
		}
		d, err := s.doctorBasics(ctx, tx, in.DoctorID, true)
		if err != nil {
			return err
		}
		if !d.offers(in.Mode) {
			return errBadMode
		}

		// Same person tapping the same slot again (a retry): give back the hold.
		err = tx.QueryRow(ctx, `
			SELECT id FROM consults
			WHERE booked_by = $1 AND doctor_id = $2 AND patient_id = $3 AND lower(during) = $4
			  AND status = 'held' AND hold_expires_at > $5`,
			userID, d.ID, patientID, start, now).Scan(&id)
		if err == nil {
			return nil
		}
		if !errors.Is(err, pgx.ErrNoRows) {
			return err
		}

		var holds int
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM consults WHERE booked_by = $1 AND status = 'held' AND hold_expires_at > $2`,
			userID, now).Scan(&holds); err != nil {
			return err
		}
		if holds >= maxHoldsAtOnce {
			return errTooManyHolds
		}

		hold := now.Add(holdFor)
		id, err = s.place(ctx, tx, placeArgs{
			doctor: d, patientID: patientID, bookedBy: userID, mode: in.Mode, start: start, now: now,
			status: "held", holdUntil: &hold, reason: in.Reason, triage: triage,
			price: priceFor(d.FeeKobo, in.Mode).TotalKobo,
		})
		created = err == nil
		return err
	})
	if err != nil {
		return nil, false, err
	}
	c, err := s.GetConsult(ctx, userID, id)
	return c, created, err
}

func (s *Service) pickPatient(ctx context.Context, tx pgx.Tx, userID, want string) (string, error) {
	var id, name string
	var err error
	if want == "" {
		err = tx.QueryRow(ctx, `SELECT id, full_name FROM patients WHERE user_id = $1`, userID).Scan(&id, &name)
	} else {
		if !uuidRE.MatchString(want) {
			return "", errConsultGone
		}
		err = tx.QueryRow(ctx, `SELECT id, full_name FROM patients WHERE id = $2 AND id IN (`+mine+`)`, userID, want).Scan(&id, &name)
	}
	if errors.Is(err, pgx.ErrNoRows) {
		return "", e(404, "patient_not_found", "We couldn't find that patient on your account.")
	}
	if err != nil {
		return "", err
	}
	if strings.TrimSpace(name) == "" {
		return "", errNoName
	}
	return id, nil
}

type placeArgs struct {
	doctor          *doctorRow
	patientID       string
	bookedBy        string
	mode            string
	start, now      time.Time
	status          string
	holdUntil       *time.Time
	reason          string
	triage          []byte
	price           int64
	rescheduledFrom *string
}

// place checks the slot is real and free, then inserts the consult. The
// database's overlap rule is the final word if two people race for it.
func (s *Service) place(ctx context.Context, tx pgx.Tx, a placeArgs) (string, error) {
	if a.start.Before(a.now.Add(bookingLead)) {
		return "", errSlotTooSoon
	}
	if a.start.After(a.now.Add(bookAhead)) {
		return "", errSlotTooFar
	}
	rules, err := loadRules(ctx, tx, a.doctor.ID)
	if err != nil {
		return "", err
	}
	var slot *span
	for _, sl := range generate(rules, a.start, a.start.Add(2*time.Hour)) {
		if sl.Start.Equal(a.start) {
			slot = &sl
			break
		}
	}
	if slot == nil {
		return "", errSlotNotOffered
	}
	busy, err := loadBusy(ctx, tx, a.doctor.ID, slot.Start, slot.End, a.now)
	if err != nil {
		return "", err
	}
	if len(busy) > 0 {
		return "", errSlotTaken
	}
	var clash bool
	if err := tx.QueryRow(ctx, `
		SELECT EXISTS (SELECT 1 FROM consults c WHERE c.patient_id = $1 AND c.during && tstzrange($3, $4) AND `+live("$2")+`)`,
		a.patientID, a.now, slot.Start, slot.End).Scan(&clash); err != nil {
		return "", err
	}
	if clash {
		return "", errPatientBusy
	}
	// Old holds still count for the overlap rule until marked expired.
	if _, err := tx.Exec(ctx, `
		UPDATE consults SET status = 'expired', updated_at = $2
		WHERE doctor_id = $1 AND status = 'held' AND hold_expires_at <= $2 AND during && tstzrange($3, $4)`,
		a.doctor.ID, a.now, slot.Start, slot.End); err != nil {
		return "", err
	}

	var id string
	err = tx.QueryRow(ctx, `
		INSERT INTO consults (patient_id, doctor_id, booked_by, mode, status, during, hold_expires_at,
		                      reason, triage_answers, price_kobo, rescheduled_from, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $5, tstzrange($6, $7, '[)'), $8, $9, $10, $11, $12, $13, $13)
		RETURNING id`,
		a.patientID, a.doctor.ID, a.bookedBy, a.mode, a.status, slot.Start, slot.End, a.holdUntil,
		a.reason, a.triage, a.price, a.rescheduledFrom, a.now).Scan(&id)
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "23P01" { // exclusion_violation
		return "", errSlotTaken
	}
	return id, err
}

// ---------- cancel, move, rate ----------

func paidFor(ctx context.Context, q querier, consultID string) (int64, error) {
	var paid int64
	err := q.QueryRow(ctx, `SELECT coalesce(sum(amount_kobo), 0) FROM payments WHERE consult_id = $1 AND status IN ('paid', 'partly_refunded')`,
		consultID).Scan(&paid)
	return paid, err
}

// CancelQuote shows the refund before the patient confirms.
func (s *Service) CancelQuote(ctx context.Context, userID, id string) (*RefundQuote, error) {
	c, err := s.getConsult(ctx, s.db, userID, id, false)
	if err != nil {
		return nil, err
	}
	if !c.CanCancel {
		return nil, errCannotCancel
	}
	paid, err := paidFor(ctx, s.db, c.ID)
	if err != nil {
		return nil, err
	}
	q := refundFor(paid, c.Start, s.now())
	return &q, nil
}

// Cancel releases the slot. The refund itself is paid out by the payments
// step; this records the decision.
func (s *Service) Cancel(ctx context.Context, userID, id, reason string) (*RefundQuote, error) {
	var quote RefundQuote
	err := s.tx(ctx, func(tx pgx.Tx) error {
		c, err := s.getConsult(ctx, tx, userID, id, true)
		if err != nil {
			return err
		}
		if c.Doctor.ID == userID && c.bookedBy != userID {
			return errConsultGone // doctors cancel through their own tools
		}
		if !c.CanCancel {
			return errCannotCancel
		}
		paid, err := paidFor(ctx, tx, c.ID)
		if err != nil {
			return err
		}
		now := s.now()
		quote = refundFor(paid, c.Start, now)
		if _, err = tx.Exec(ctx, `
			UPDATE consults SET status = 'cancelled', cancelled_at = $2, cancel_reason = NULLIF($3, ''), updated_at = $2
			WHERE id = $1`, c.ID, now, clip(reason, 300)); err != nil {
			return err
		}
		if quote.RefundKobo > 0 {
			if _, err = payments.QueueConsultRefund(ctx, tx, c.ID, quote.RefundKobo, "Cancelled by patient", userID, now); err != nil {
				return err
			}
		}
		return announce(ctx, tx, c, "cancelled", true)
	})
	if err != nil {
		return nil, err
	}
	return &quote, nil
}

// Reschedule moves a consult to another slot with the same doctor and mode.
// The old slot is released in the same transaction; any payment moves over.
func (s *Service) Reschedule(ctx context.Context, userID, id string, start time.Time) (*Consult, error) {
	var newID string
	err := s.tx(ctx, func(tx pgx.Tx) error {
		c, err := s.getConsult(ctx, tx, userID, id, true)
		if err != nil {
			return err
		}
		if c.Doctor.ID == userID && c.bookedBy != userID {
			return errConsultGone
		}
		if !c.CanMove {
			if c.CanCancel {
				return errTooLateToMove
			}
			return errCannotCancel
		}
		now := s.now()
		var triage []byte
		if err := tx.QueryRow(ctx, `SELECT triage_answers FROM consults WHERE id = $1`, c.ID).Scan(&triage); err != nil {
			return err
		}
		d, err := s.doctorBasics(ctx, tx, c.Doctor.ID, true)
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `
			UPDATE consults SET status = 'cancelled', cancelled_at = $2, cancel_reason = 'rescheduled', updated_at = $2
			WHERE id = $1`, c.ID, now); err != nil {
			return err
		}
		var hold *time.Time
		if c.Status == "held" {
			h := now.Add(holdFor)
			hold = &h
		}
		newID, err = s.place(ctx, tx, placeArgs{
			doctor: d, patientID: c.Patient.ID, bookedBy: c.bookedBy, mode: c.Mode, start: start.UTC(), now: now,
			status: c.Status, holdUntil: hold, reason: c.Reason, triage: triage, price: c.PriceKobo,
			rescheduledFrom: &c.ID,
		})
		if err != nil {
			return err
		}
		if _, err = tx.Exec(ctx, `UPDATE payments SET consult_id = $2, updated_at = $3 WHERE consult_id = $1`, c.ID, newID, now); err != nil {
			return err
		}
		return realtime.Publish(ctx, tx, []string{c.Doctor.ID}, realtime.QueueUpdated, map[string]string{"consult_id": newID})
	})
	if err != nil {
		return nil, err
	}
	return s.GetConsult(ctx, userID, newID)
}

// Rate adds the patient's stars to a finished consult, once.
func (s *Service) Rate(ctx context.Context, userID, id string, stars int, comment string) error {
	if stars < 1 || stars > 5 {
		return errBadStars
	}
	return s.tx(ctx, func(tx pgx.Tx) error {
		c, err := s.getConsult(ctx, tx, userID, id, true)
		if err != nil {
			return err
		}
		if c.bookedBy != userID {
			return errConsultGone
		}
		if c.Status != "completed" {
			return errCannotRate
		}
		tag, err := tx.Exec(ctx, `
			INSERT INTO ratings (consult_id, stars, comment, created_at) VALUES ($1, $2, NULLIF($3, ''), $4)
			ON CONFLICT (consult_id) DO NOTHING`, c.ID, stars, clip(comment, 1000), s.now())
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			return errAlreadyRated
		}
		_, err = tx.Exec(ctx, `UPDATE doctors SET rating_sum = rating_sum + $2, rating_count = rating_count + 1 WHERE user_id = $1`,
			c.Doctor.ID, stars)
		return err
	})
}

// ExpireHolds marks unpaid holds past their time as expired. Run it on a timer.
func (s *Service) ExpireHolds(ctx context.Context) (int64, error) {
	now := s.now()
	tag, err := s.db.Exec(ctx, `UPDATE consults SET status = 'expired', updated_at = $1 WHERE status = 'held' AND hold_expires_at <= $1`, now)
	return tag.RowsAffected(), err
}

// ---------- helpers ----------

func (s *Service) tx(ctx context.Context, fn func(pgx.Tx) error) error {
	return pgx.BeginFunc(ctx, s.db, fn)
}

func clip(v string, n int) string {
	v = strings.TrimSpace(v)
	if utf8.RuneCountInString(v) > n {
		v = string([]rune(v)[:n])
	}
	return v
}
