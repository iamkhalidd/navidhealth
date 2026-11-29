package admin

import (
	"context"
	"encoding/csv"
	"fmt"
	"io"
	"net/netip"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/notify"
	"github.com/navid/backend/internal/realtime"
)

// Consults and payments for admins: find a booking, see how it was paid,
// cancel it with a refund. Admins never see the reason for the visit,
// triage answers or notes.

// ---------- consults ----------

type ConsultRow struct {
	ID        string    `json:"id"`
	At        time.Time `json:"at"`
	Ends      time.Time `json:"ends"`
	Mode      string    `json:"mode"`
	Status    string    `json:"status"`
	DoctorID  string    `json:"doctor_id"`
	Doctor    string    `json:"doctor"`
	PatientID string    `json:"patient_id"`
	NavidID   string    `json:"navid_id"`
	Patient   string    `json:"patient"`
	Price     string    `json:"price"`
	Paid      string    `json:"paid"`     // "₦25,000", or "₦0"
	Payment   string    `json:"payment"`  // paid, pending, failed, refunded, partly_refunded, unpaid
	Refunded  string    `json:"refunded"` // refunds started or sent, "₦0" when none
}

const consultSelect = `
	SELECT c.id, lower(c.during), upper(c.during), c.mode::text, c.status::text,
	       d.user_id, d.title || ' ' || d.full_name, p.id, p.navid_id, p.full_name, c.price_kobo,
	       coalesce((SELECT sum(x.amount_kobo) FROM payments x WHERE x.consult_id = c.id AND x.status IN ('paid', 'partly_refunded', 'refunded')), 0),
	       coalesce((SELECT x.status::text FROM payments x WHERE x.consult_id = c.id ORDER BY (x.status IN ('paid', 'partly_refunded', 'refunded')) DESC, x.created_at DESC LIMIT 1), 'unpaid'),
	       coalesce((SELECT sum(r.amount_kobo) FROM refunds r JOIN payments x ON x.id = r.payment_id WHERE x.consult_id = c.id AND r.status <> 'rejected'), 0)
	FROM consults c
	JOIN doctors d ON d.user_id = c.doctor_id
	JOIN patients p ON p.id = c.patient_id`

func scanConsult(r pgx.Row) (*ConsultRow, error) {
	var c ConsultRow
	var price, paid, refunded int64
	if err := r.Scan(&c.ID, &c.At, &c.Ends, &c.Mode, &c.Status, &c.DoctorID, &c.Doctor, &c.PatientID, &c.NavidID,
		&c.Patient, &price, &paid, &c.Payment, &refunded); err != nil {
		return nil, err
	}
	c.At, c.Ends = c.At.UTC(), c.Ends.UTC()
	c.Price, c.Paid, c.Refunded = naira(price), naira(paid), naira(refunded)
	return &c, nil
}

type ConsultFilter struct {
	View      string // upcoming (default), today, past, cancelled, all
	Q         string // Navid ID, patient or doctor name, or a consult id
	DoctorID  string
	PatientID string
}

// Consults lists bookings. Slots that were only held and let go never show.
func (s *Service) Consults(ctx context.Context, f ConsultFilter) ([]*ConsultRow, error) {
	now := s.now()
	var args []any
	where := []string{`c.status NOT IN ('held', 'expired')`}
	order := `lower(c.during) DESC`
	switch f.View {
	case "", "upcoming":
		args = append(args, now)
		where = append(where, `c.status IN ('booked', 'waiting', 'in_progress') AND upper(c.during) > $1`)
		order = `lower(c.during)`
	case "today":
		l := now.In(lagos)
		from := time.Date(l.Year(), l.Month(), l.Day(), 0, 0, 0, 0, lagos)
		args = append(args, from, from.AddDate(0, 0, 1))
		where = append(where, `c.during && tstzrange($1, $2)`)
		order = `lower(c.during)`
	case "past":
		args = append(args, now)
		where = append(where, `c.status IN ('completed', 'no_show', 'note_to_sign') OR (c.status IN ('booked', 'waiting') AND upper(c.during) <= $1)`)
	case "cancelled":
		where = append(where, `c.status = 'cancelled'`)
	case "all":
	default:
		return nil, bad("bad_view", "Choose upcoming, today, past, cancelled or all.")
	}
	add := func(cond string, v any) {
		args = append(args, v)
		where = append(where, strings.ReplaceAll(cond, "$?", fmt.Sprintf("$%d", len(args))))
	}
	if f.DoctorID != "" {
		if !isUUID(f.DoctorID) {
			return nil, bad("bad_doctor", "That doctor isn't right.")
		}
		add(`c.doctor_id = $?`, f.DoctorID)
	}
	if f.PatientID != "" {
		if !isUUID(f.PatientID) {
			return nil, bad("bad_patient", "That patient isn't right.")
		}
		add(`c.patient_id = $?`, f.PatientID)
	}
	if q := clean(f.Q, 80); q != "" {
		if isUUID(q) {
			add(`c.id = $?`, q)
		} else {
			args = append(args, strings.ToUpper(q), "%"+likeEscape(q)+"%")
			n := len(args)
			where = append(where, fmt.Sprintf(`(p.navid_id = $%d OR p.full_name ILIKE $%d OR d.full_name ILIKE $%d)`, n-1, n, n))
		}
	}
	sql := consultSelect + ` WHERE (` + strings.Join(where, `) AND (`) + `) ORDER BY ` + order + ` LIMIT 200`
	rows, err := s.db.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []*ConsultRow{}
	for rows.Next() {
		c, err := scanConsult(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, c)
	}
	return out, rows.Err()
}

type PaymentLine struct {
	ID        string     `json:"id"`
	Reference string     `json:"reference"`
	Method    string     `json:"method"`
	Status    string     `json:"status"`
	Amount    string     `json:"amount"`
	Kobo      int64      `json:"amount_kobo"`
	Fee       string     `json:"fee"`
	PaidWith  *string    `json:"paid_with"`
	PaidAt    *time.Time `json:"paid_at"`
	CreatedAt time.Time  `json:"created_at"`
	// Left to refund: paid less refunds that weren't rejected.
	RefundableKobo int64 `json:"refundable_kobo"`
}

type ConsultDetail struct {
	ConsultRow
	BookedAt       time.Time      `json:"booked_at"`
	StartedAt      *time.Time     `json:"started_at"`
	EndedAt        *time.Time     `json:"ended_at"`
	CancelledAt    *time.Time     `json:"cancelled_at"`
	Rescheduled    bool           `json:"rescheduled"` // moved here from another slot
	Stars          *int           `json:"stars"`
	Payments       []*PaymentLine `json:"payments"`
	Refunds        []*Refund      `json:"refunds"`
	CanCancel      bool           `json:"can_cancel"`
	RefundableKobo int64          `json:"refundable_kobo"`
}

// Consult opens one booking. It's logged against the patient.
func (s *Service) Consult(ctx context.Context, adminID, id string, ip netip.Addr) (*ConsultDetail, error) {
	if !isUUID(id) {
		return nil, errNotFound
	}
	d, err := s.consultDetail(ctx, s.db, id)
	if err != nil {
		return nil, err
	}
	if err := logAccess(ctx, s.db, adminID, d.PatientID, "consult", "view", "consult", id, ip, ""); err != nil {
		return nil, err
	}
	return d, nil
}

func (s *Service) consultDetail(ctx context.Context, q querier, id string) (*ConsultDetail, error) {
	c, err := scanConsult(q.QueryRow(ctx, consultSelect+` WHERE c.id = $1`, id))
	if err != nil {
		return nil, notFound(err)
	}
	d := &ConsultDetail{ConsultRow: *c}
	var stars *int16
	if err := q.QueryRow(ctx, `
		SELECT c.created_at, c.started_at, c.ended_at, c.cancelled_at, c.rescheduled_from IS NOT NULL,
		       (SELECT r.stars FROM ratings r WHERE r.consult_id = c.id)
		FROM consults c WHERE c.id = $1`, id).
		Scan(&d.BookedAt, &d.StartedAt, &d.EndedAt, &d.CancelledAt, &d.Rescheduled, &stars); err != nil {
		return nil, err
	}
	if stars != nil {
		v := int(*stars)
		d.Stars = &v
	}
	d.BookedAt = d.BookedAt.UTC()
	d.StartedAt, d.EndedAt, d.CancelledAt = utc(d.StartedAt), utc(d.EndedAt), utc(d.CancelledAt)
	rows, err := q.Query(ctx, `
		SELECT x.id, x.reference, x.method::text, x.status::text, x.amount_kobo, x.fee_kobo, x.paid_with, x.paid_at, x.created_at,
		       CASE WHEN x.status IN ('paid', 'partly_refunded') THEN x.amount_kobo - coalesce((SELECT sum(r.amount_kobo) FROM refunds r WHERE r.payment_id = x.id AND r.status <> 'rejected'), 0) ELSE 0 END
		FROM payments x WHERE x.consult_id = $1 ORDER BY x.created_at`, id)
	if err != nil {
		return nil, err
	}
	d.Payments, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (*PaymentLine, error) {
		var p PaymentLine
		var fee int64
		err := r.Scan(&p.ID, &p.Reference, &p.Method, &p.Status, &p.Kobo, &fee, &p.PaidWith, &p.PaidAt, &p.CreatedAt, &p.RefundableKobo)
		p.Amount, p.Fee = naira(p.Kobo), naira(fee)
		p.PaidAt, p.CreatedAt = utc(p.PaidAt), p.CreatedAt.UTC()
		p.RefundableKobo = max(p.RefundableKobo, 0)
		return &p, err
	})
	if err != nil {
		return nil, err
	}
	for _, p := range d.Payments {
		d.RefundableKobo += p.RefundableKobo
	}
	rrows, err := q.Query(ctx, refundSelect+` WHERE p.consult_id = $1 ORDER BY r.created_at`, id)
	if err != nil {
		return nil, err
	}
	defer rrows.Close()
	d.Refunds = []*Refund{}
	for rrows.Next() {
		x, err := scanRefund(rrows)
		if err != nil {
			return nil, err
		}
		d.Refunds = append(d.Refunds, x)
	}
	if err := rrows.Err(); err != nil {
		return nil, err
	}
	d.CanCancel = d.Status == "booked" || d.Status == "waiting"
	return d, nil
}

// CancelConsult cancels a booking for the patient and doctor, for example
// when the doctor is suspended or can't make it. With refund, everything
// paid and not yet refunded goes back; over ₦20,000 a second admin approves.
func (s *Service) CancelConsult(ctx context.Context, adminID, role, id, reason string, refund bool, ip netip.Addr) (*ConsultDetail, error) {
	if reason = clean(reason, 300); reason == "" {
		return nil, bad("reason_required", "Say why. The patient and doctor are told it was cancelled.")
	}
	if refund && !Can(role, PermRefundRequest) {
		return nil, errForbidden
	}
	if !isUUID(id) {
		return nil, errNotFound
	}
	var out *ConsultDetail
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var status, doctorID, bookedBy string
		var patientUser *string
		err := tx.QueryRow(ctx, `
			SELECT c.status::text, c.doctor_id, c.booked_by, p.user_id
			FROM consults c JOIN patients p ON p.id = c.patient_id WHERE c.id = $1 FOR UPDATE OF c`, id).
			Scan(&status, &doctorID, &bookedBy, &patientUser)
		if err != nil {
			return notFound(err)
		}
		if status != "booked" && status != "waiting" {
			return conflict("not_cancellable", "Only a booked consult that hasn't started can be cancelled.")
		}
		now := s.now()
		if _, err := tx.Exec(ctx, `UPDATE consults SET status = 'cancelled', cancelled_at = $2, cancel_reason = $3, updated_at = $2 WHERE id = $1`,
			id, now, "Cancelled by Navid: "+reason); err != nil {
			return err
		}
		c, err := s.consultDetail(ctx, tx, id)
		if err != nil {
			return err
		}
		var back int64
		if refund {
			for _, p := range c.Payments {
				if p.RefundableKobo <= 0 {
					continue
				}
				next := "approved"
				if p.RefundableKobo > secondAdminOver {
					next = "awaiting_second_approval"
				}
				var rid string
				if err := tx.QueryRow(ctx, `INSERT INTO refunds (payment_id, amount_kobo, reason, status, requested_by, approved_by, created_at, updated_at)
					VALUES ($1, $2, $3, $4, $5, $5, $6, $6) RETURNING id`,
					p.ID, p.RefundableKobo, "Consult cancelled by Navid: "+reason, next, adminID, now).Scan(&rid); err != nil {
					return err
				}
				if err := logAccess(ctx, tx, adminID, c.PatientID, "payment", "decision", "refund", rid, ip, "requested "+naira(p.RefundableKobo)); err != nil {
					return err
				}
				back += p.RefundableKobo
			}
		}
		when := c.At.In(lagos).Format("Mon 2 Jan, 15:04")
		body := "Navid cancelled your consult with " + c.Doctor + " on " + when + "."
		if back > 0 {
			body += " " + naira(back) + " is being refunded to how you paid."
		} else if c.RefundableKobo > 0 {
			body += " Support will contact you about your payment."
		}
		for _, u := range uniq(bookedBy, deref(patientUser)) {
			if _, err := notify.Add(ctx, tx, u, notify.Notice{
				Kind: notify.KindConsult, Title: "Consult cancelled", Body: body,
				Route: "/consult/" + id, Data: map[string]string{"consult_id": id},
				DedupeKey: "admin-cancel:" + id,
			}); err != nil {
				return err
			}
		}
		if _, err := notify.Add(ctx, tx, doctorID, notify.Notice{
			Kind: notify.KindConsult, Title: "Consult cancelled",
			Body:  "Navid cancelled your consult on " + when + ". The slot is free again.",
			Route: "/d/consults/" + id, Data: map[string]string{"consult_id": id},
			DedupeKey: "admin-cancel:" + id,
		}); err != nil {
			return err
		}
		everyone := uniq(bookedBy, deref(patientUser), doctorID)
		if err := realtime.Publish(ctx, tx, everyone, realtime.ConsultStatus, map[string]string{"consult_id": id, "status": "cancelled"}); err != nil {
			return err
		}
		if err := realtime.Publish(ctx, tx, []string{doctorID}, realtime.QueueUpdated, map[string]string{"consult_id": id}); err != nil {
			return err
		}
		if err := logAccess(ctx, tx, adminID, c.PatientID, "consult", "change", "consult_cancelled", id, ip, reason); err != nil {
			return err
		}
		out, err = s.consultDetail(ctx, tx, id)
		return err
	})
	return out, err
}

func uniq(ids ...string) []string {
	out := []string{}
	for _, id := range ids {
		if id != "" && !contains(out, id) {
			out = append(out, id)
		}
	}
	return out
}

func contains(list []string, v string) bool {
	for _, x := range list {
		if x == v {
			return true
		}
	}
	return false
}

// ---------- payments ----------

type PaymentRow struct {
	ID            string     `json:"id"`
	Reference     string     `json:"reference"`
	CreatedAt     time.Time  `json:"created_at"`
	PaidAt        *time.Time `json:"paid_at"`
	Method        string     `json:"method"`
	Provider      string     `json:"provider"`
	Status        string     `json:"status"`
	Amount        string     `json:"amount"`
	AmountKobo    int64      `json:"amount_kobo"`
	Fee           string     `json:"fee"`
	PaidWith      *string    `json:"paid_with"`
	Failure       *string    `json:"failure_reason"`
	Refunded      string     `json:"refunded"`       // sent back
	RefundPending string     `json:"refund_pending"` // started, not yet sent
	Payer         string     `json:"payer"`
	NavidID       string     `json:"navid_id"`
	Doctor        string     `json:"doctor"`
	ConsultID     string     `json:"consult_id"`
}

type PaymentTotals struct {
	Count         int    `json:"count"`
	Paid          string `json:"paid"`           // paid in, including what was later refunded
	Fees          string `json:"fees"`           // provider fees
	Refunded      string `json:"refunded"`       // refunds sent
	RefundPending string `json:"refund_pending"` // refunds approved or waiting
	Net           string `json:"net"`            // paid less fees and refunds sent or pending
}

type PaymentList struct {
	Payments []*PaymentRow `json:"payments"`
	Totals   PaymentTotals `json:"totals"`
	More     bool          `json:"more"` // more than the page shows; narrow the dates
}

type PaymentFilter struct {
	Status   string // "" (all), paid, pending, failed, refunded, partly_refunded
	Q        string // reference, Navid ID or payer name
	From, To string // YYYY-MM-DD in Lagos
	Limit    int
}

const paymentFrom = `
	FROM payments x
	JOIN consults c ON c.id = x.consult_id
	JOIN doctors d ON d.user_id = c.doctor_id
	JOIN patients p ON p.id = c.patient_id`

func (f PaymentFilter) where() (string, []any, error) {
	var where []string
	var args []any
	add := func(cond string, v any) {
		args = append(args, v)
		where = append(where, strings.ReplaceAll(cond, "$?", fmt.Sprintf("$%d", len(args))))
	}
	switch f.Status {
	case "":
	case "paid", "pending", "failed", "refunded", "partly_refunded":
		add(`x.status::text = $?`, f.Status)
	default:
		return "", nil, bad("bad_status", "That isn't a payment status.")
	}
	from, err := parseDay(f.From, false)
	if err != nil {
		return "", nil, err
	}
	to, err := parseDay(f.To, true)
	if err != nil {
		return "", nil, err
	}
	if from != nil {
		add(`x.created_at >= $?`, *from)
	}
	if to != nil {
		add(`x.created_at < $?`, *to)
	}
	if q := clean(f.Q, 80); q != "" {
		args = append(args, strings.ToUpper(q), "%"+likeEscape(q)+"%")
		n := len(args)
		where = append(where, fmt.Sprintf(`(upper(x.reference) = $%d OR p.navid_id = $%d OR p.full_name ILIKE $%d)`, n-1, n-1, n))
	}
	if len(where) == 0 {
		return "", args, nil
	}
	return ` WHERE (` + strings.Join(where, `) AND (`) + `)`, args, nil
}

// Payments lists payments newest first, with totals for the whole filter.
func (s *Service) Payments(ctx context.Context, f PaymentFilter) (*PaymentList, error) {
	where, args, err := f.where()
	if err != nil {
		return nil, err
	}
	limit := f.Limit
	if limit <= 0 || limit > 5000 {
		limit = 200
	}
	rows, err := s.db.Query(ctx, `
		SELECT x.id, x.reference, x.created_at, x.paid_at, x.method::text, x.provider, x.status::text, x.amount_kobo, x.fee_kobo,
		       x.paid_with, x.failure_reason,
		       coalesce((SELECT sum(r.amount_kobo) FROM refunds r WHERE r.payment_id = x.id AND r.status = 'paid'), 0),
		       coalesce((SELECT sum(r.amount_kobo) FROM refunds r WHERE r.payment_id = x.id AND r.status IN ('requested', 'awaiting_second_approval', 'approved')), 0),
		       p.full_name, p.navid_id, d.title || ' ' || d.full_name, c.id`+paymentFrom+where+
		fmt.Sprintf(` ORDER BY x.created_at DESC LIMIT %d`, limit+1), args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := &PaymentList{Payments: []*PaymentRow{}}
	for rows.Next() {
		var x PaymentRow
		var fee, refunded, pending int64
		if err := rows.Scan(&x.ID, &x.Reference, &x.CreatedAt, &x.PaidAt, &x.Method, &x.Provider, &x.Status, &x.AmountKobo, &fee,
			&x.PaidWith, &x.Failure, &refunded, &pending, &x.Payer, &x.NavidID, &x.Doctor, &x.ConsultID); err != nil {
			return nil, err
		}
		x.CreatedAt, x.PaidAt = x.CreatedAt.UTC(), utc(x.PaidAt)
		x.Amount, x.Fee, x.Refunded, x.RefundPending = naira(x.AmountKobo), naira(fee), naira(refunded), naira(pending)
		out.Payments = append(out.Payments, &x)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	if len(out.Payments) > limit {
		out.Payments, out.More = out.Payments[:limit], true
	}
	var paid, fees, refunded, pending int64
	if err := s.db.QueryRow(ctx, `
		SELECT count(*),
		       coalesce(sum(x.amount_kobo) FILTER (WHERE x.status IN ('paid', 'partly_refunded', 'refunded')), 0),
		       coalesce(sum(x.fee_kobo) FILTER (WHERE x.status IN ('paid', 'partly_refunded', 'refunded')), 0),
		       coalesce(sum((SELECT sum(r.amount_kobo) FROM refunds r WHERE r.payment_id = x.id AND r.status = 'paid')), 0),
		       coalesce(sum((SELECT sum(r.amount_kobo) FROM refunds r WHERE r.payment_id = x.id AND r.status IN ('requested', 'awaiting_second_approval', 'approved'))), 0)`+
		paymentFrom+where, args...).Scan(&out.Totals.Count, &paid, &fees, &refunded, &pending); err != nil {
		return nil, err
	}
	out.Totals.Paid, out.Totals.Fees = naira(paid), naira(fees)
	out.Totals.Refunded, out.Totals.RefundPending = naira(refunded), naira(pending)
	out.Totals.Net = naira(max(paid-fees-refunded-pending, 0))
	return out, nil
}

// PaymentsCSV writes up to 5,000 payments for the filter. It's logged.
func (s *Service) PaymentsCSV(ctx context.Context, adminID string, f PaymentFilter, ip netip.Addr, w io.Writer) error {
	f.Limit = 5000
	list, err := s.Payments(ctx, f)
	if err != nil {
		return err
	}
	if err := logAccess(ctx, s.db, adminID, "", "payment", "export", "payments", "", ip, ""); err != nil {
		return err
	}
	cw := csv.NewWriter(w)
	_ = cw.Write([]string{"reference", "created_at", "paid_at", "method", "provider", "status", "amount", "fee", "refunded", "refund_pending", "payer", "navid_id", "doctor", "consult_id"})
	for _, x := range list.Payments {
		paid := ""
		if x.PaidAt != nil {
			paid = x.PaidAt.Format(time.RFC3339)
		}
		_ = cw.Write([]string{safeCell(x.Reference), x.CreatedAt.Format(time.RFC3339), paid, x.Method, x.Provider, x.Status,
			x.Amount, x.Fee, x.Refunded, x.RefundPending, safeCell(x.Payer), x.NavidID, safeCell(x.Doctor), x.ConsultID})
	}
	cw.Flush()
	return cw.Error()
}
