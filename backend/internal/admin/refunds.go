package admin

import (
	"context"
	"fmt"
	"net/netip"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/payments"
)

// secondAdminOver: refunds above ₦20,000 need a second admin (the database
// checks this too).
const secondAdminOver = payments.AutoRefundLimit

type Refund struct {
	ID           string    `json:"id"`
	PaymentID    string    `json:"payment_id"`
	TicketID     *string   `json:"ticket_id"`
	AmountKobo   int64     `json:"amount_kobo"`
	Amount       string    `json:"amount"` // "₦25,000"
	Reason       string    `json:"reason"`
	Status       string    `json:"status"` // requested, awaiting_second_approval, approved, paid, rejected
	RequestedBy  string    `json:"requested_by"`
	ApprovedBy   *string   `json:"approved_by"`
	SecondBy     *string   `json:"second_approver"`
	RejectReason *string   `json:"reject_reason"`
	NeedsSecond  bool      `json:"needs_second_admin"`
	Who          string    `json:"who"` // the person who paid
	CreatedAt    time.Time `json:"created_at"`
	UpdatedAt    time.Time `json:"updated_at"`
}

const refundSelect = `
	SELECT r.id, r.payment_id, r.ticket_id, r.amount_kobo, r.reason, r.status::text,
	       coalesce(nullif(rq.display_name, ''), rq.email::text, rq.role::text),
	       (SELECT coalesce(nullif(a.display_name, ''), a.email::text) FROM users a WHERE a.id = r.approved_by),
	       (SELECT coalesce(nullif(a.display_name, ''), a.email::text) FROM users a WHERE a.id = r.second_approver),
	       r.reject_reason, coalesce(nullif(pt.full_name, ''), 'Navid user'), r.created_at, r.updated_at
	FROM refunds r
	JOIN users rq ON rq.id = r.requested_by
	JOIN payments p ON p.id = r.payment_id
	LEFT JOIN patients pt ON pt.user_id = p.payer_id`

func scanRefund(r pgx.Row) (*Refund, error) {
	var x Refund
	if err := r.Scan(&x.ID, &x.PaymentID, &x.TicketID, &x.AmountKobo, &x.Reason, &x.Status, &x.RequestedBy,
		&x.ApprovedBy, &x.SecondBy, &x.RejectReason, &x.Who, &x.CreatedAt, &x.UpdatedAt); err != nil {
		return nil, err
	}
	x.Amount = naira(x.AmountKobo)
	x.NeedsSecond = x.AmountKobo > secondAdminOver
	x.CreatedAt, x.UpdatedAt = x.CreatedAt.UTC(), x.UpdatedAt.UTC()
	return &x, nil
}

func (s *Service) refunds(ctx context.Context, where string, args ...any) ([]*Refund, error) {
	rows, err := s.db.Query(ctx, refundSelect+` WHERE `+where+` ORDER BY r.created_at LIMIT 200`, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []*Refund{}
	for rows.Next() {
		x, err := scanRefund(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, x)
	}
	return out, rows.Err()
}

// Refunds lists refunds by status; "waiting" (the default) is those that
// need an admin.
func (s *Service) Refunds(ctx context.Context, status string) ([]*Refund, error) {
	switch status {
	case "", "waiting":
		return s.refunds(ctx, `r.status IN ('requested', 'awaiting_second_approval')`)
	case "requested", "awaiting_second_approval", "approved", "paid", "rejected":
		return s.refunds(ctx, `r.status::text = $1`, status)
	}
	return nil, bad("bad_status", "That isn't a refund status.")
}

type NewRefund struct {
	PaymentID  string `json:"payment_id"`
	TicketID   string `json:"ticket_id"`
	AmountKobo int64  `json:"amount_kobo"`
	Reason     string `json:"reason"`
}

// RequestRefund starts a refund. The admin who asks counts as the first
// approval: up to ₦20,000 goes straight to the refund worker; more waits for
// a second admin.
func (s *Service) RequestRefund(ctx context.Context, adminID string, in NewRefund, ip netip.Addr) (*Refund, error) {
	if !isUUID(in.PaymentID) {
		return nil, bad("bad_payment", "Choose the payment to refund.")
	}
	if in.TicketID != "" && !isUUID(in.TicketID) {
		return nil, bad("bad_ticket", "That ticket isn't right.")
	}
	if in.AmountKobo <= 0 {
		return nil, bad("bad_amount", "Choose an amount to refund.")
	}
	reason := clean(in.Reason, 300)
	if reason == "" {
		return nil, bad("reason_required", "Say why this is refunded.")
	}
	var id string
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var paid, already int64
		var status string
		var patientID *string
		err := tx.QueryRow(ctx, `
			SELECT p.amount_kobo, p.status::text, coalesce((SELECT sum(r.amount_kobo) FROM refunds r WHERE r.payment_id = p.id AND r.status <> 'rejected'), 0),
			       (SELECT c.patient_id FROM consults c WHERE c.id = p.consult_id)
			FROM payments p WHERE p.id = $1 FOR UPDATE OF p`, in.PaymentID).Scan(&paid, &status, &already, &patientID)
		if err != nil {
			return notFound(err)
		}
		if status != "paid" && status != "partly_refunded" {
			return conflict("not_refundable", "Only a paid payment can be refunded.")
		}
		if left := paid - already; in.AmountKobo > left {
			return conflict("too_much", "That's more than is left to refund: "+naira(max(left, 0))+".")
		}
		if in.TicketID != "" {
			var ok bool
			if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM support_tickets WHERE id = $1)`, in.TicketID).Scan(&ok); err != nil {
				return err
			}
			if !ok {
				return bad("bad_ticket", "That ticket isn't right.")
			}
		}
		next := "approved"
		if in.AmountKobo > secondAdminOver {
			next = "awaiting_second_approval"
		}
		now := s.now()
		if err := tx.QueryRow(ctx, `INSERT INTO refunds (payment_id, ticket_id, amount_kobo, reason, status, requested_by, approved_by, created_at, updated_at)
			VALUES ($1, nullif($2, '')::uuid, $3, $4, $5, $6, $6, $7, $7) RETURNING id`,
			in.PaymentID, in.TicketID, in.AmountKobo, reason, next, adminID, now).Scan(&id); err != nil {
			return err
		}
		if in.TicketID != "" {
			note := fmt.Sprintf("Refund of %s started: %s.", naira(in.AmountKobo), reason)
			if next == "awaiting_second_approval" {
				note += " Waiting for a second admin."
			}
			if _, err := tx.Exec(ctx, `INSERT INTO ticket_messages (ticket_id, author_id, body, internal, created_at) VALUES ($1, $2, $3, true, $4)`,
				in.TicketID, adminID, note, now); err != nil {
				return err
			}
		}
		return logAccess(ctx, tx, adminID, deref(patientID), "payment", "decision", "refund", id, ip, "requested "+naira(in.AmountKobo))
	})
	if err != nil {
		return nil, err
	}
	return scanRefund(s.db.QueryRow(ctx, refundSelect+` WHERE r.id = $1`, id))
}

// ApproveRefund approves a waiting refund. Over ₦20,000, the first approval
// waits for a second, different admin.
func (s *Service) ApproveRefund(ctx context.Context, adminID, id string, ip netip.Addr) (*Refund, error) {
	if !isUUID(id) {
		return nil, errNotFound
	}
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var status string
		var amount int64
		var first, patientID *string
		if err := tx.QueryRow(ctx, `SELECT r.status::text, r.amount_kobo, r.approved_by,
				(SELECT c.patient_id FROM payments p JOIN consults c ON c.id = p.consult_id WHERE p.id = r.payment_id)
			FROM refunds r WHERE r.id = $1 FOR UPDATE OF r`, id).Scan(&status, &amount, &first, &patientID); err != nil {
			return notFound(err)
		}
		what := "approved"
		switch status {
		case "requested":
			next := "approved"
			if amount > secondAdminOver {
				next, what = "awaiting_second_approval", "first approval"
			}
			if _, err := tx.Exec(ctx, `UPDATE refunds SET status = $2, approved_by = $3, second_approver = NULL WHERE id = $1`, id, next, adminID); err != nil {
				return err
			}
		case "awaiting_second_approval":
			if first != nil && *first == adminID {
				return conflict("needs_second_admin", "Refunds over ₦20,000 need a second admin. Ask someone else to approve it.")
			}
			if _, err := tx.Exec(ctx, `UPDATE refunds SET status = 'approved', second_approver = $2 WHERE id = $1`, id, adminID); err != nil {
				return err
			}
			what = "second approval"
		default:
			return conflict("not_waiting", "This refund isn't waiting for approval.")
		}
		return logAccess(ctx, tx, adminID, deref(patientID), "payment", "decision", "refund", id, ip, what)
	})
	if err != nil {
		return nil, err
	}
	return scanRefund(s.db.QueryRow(ctx, refundSelect+` WHERE r.id = $1`, id))
}

// RejectRefund turns a waiting refund down with a reason.
func (s *Service) RejectRefund(ctx context.Context, adminID, id, reason string, ip netip.Addr) (*Refund, error) {
	if !isUUID(id) {
		return nil, errNotFound
	}
	reason = clean(reason, 300)
	if reason == "" {
		return nil, bad("reason_required", "Say why this refund is turned down.")
	}
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var status string
		var patientID *string
		if err := tx.QueryRow(ctx, `SELECT r.status::text,
				(SELECT c.patient_id FROM payments p JOIN consults c ON c.id = p.consult_id WHERE p.id = r.payment_id)
			FROM refunds r WHERE r.id = $1 FOR UPDATE OF r`, id).Scan(&status, &patientID); err != nil {
			return notFound(err)
		}
		if status != "requested" && status != "awaiting_second_approval" {
			return conflict("not_waiting", "This refund isn't waiting for approval.")
		}
		if _, err := tx.Exec(ctx, `UPDATE refunds SET status = 'rejected', reject_reason = $2 WHERE id = $1`, id, reason); err != nil {
			return err
		}
		return logAccess(ctx, tx, adminID, deref(patientID), "payment", "decision", "refund", id, ip, "rejected: "+reason)
	})
	if err != nil {
		return nil, err
	}
	return scanRefund(s.db.QueryRow(ctx, refundSelect+` WHERE r.id = $1`, id))
}
