package admin

import (
	"context"
	"fmt"
	"net/netip"
	"regexp"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/notify"
)

type TicketRow struct {
	ID         string     `json:"id"`
	Number     int64      `json:"number"`
	Kind       string     `json:"kind"`   // refund, complaint, clinical_complaint, tech
	Status     string     `json:"status"` // open, waiting, escalated, resolved
	Subject    string     `json:"subject"`
	Who        string     `json:"who"`     // the person's name
	Contact    string     `json:"contact"` // masked: "Patient · +234 803 ••• 4471"
	Clinical   bool       `json:"clinical"`
	AssignedTo *string    `json:"assigned_to"` // admin name
	CreatedAt  time.Time  `json:"created_at"`
	UpdatedAt  time.Time  `json:"updated_at"`
	LastAt     *time.Time `json:"last_message_at"`
}

const ticketCols = `t.id, t.number, t.kind::text, t.status::text, t.subject,
	coalesce(d.title || ' ' || d.full_name, nullif(pt.full_name, ''), u.display_name, 'Navid user'),
	u.role::text, u.phone, d.folio_number,
	(SELECT coalesce(nullif(a.display_name, ''), a.email::text) FROM users a WHERE a.id = t.assigned_to),
	t.created_at, t.updated_at,
	(SELECT max(m.created_at) FROM ticket_messages m WHERE m.ticket_id = t.id)`

const ticketFrom = ` FROM support_tickets t
	JOIN users u ON u.id = t.user_id
	LEFT JOIN doctors d ON d.user_id = t.user_id
	LEFT JOIN patients pt ON pt.user_id = t.user_id`

func scanTicket(r pgx.Row) (*TicketRow, error) {
	var t TicketRow
	var role string
	var phone, folio *string
	if err := r.Scan(&t.ID, &t.Number, &t.Kind, &t.Status, &t.Subject, &t.Who, &role, &phone, &folio,
		&t.AssignedTo, &t.CreatedAt, &t.UpdatedAt, &t.LastAt); err != nil {
		return nil, err
	}
	switch {
	case folio != nil:
		t.Contact = "Doctor · MDCN " + *folio
	case role == "patient":
		t.Contact = "Patient · " + maskPhone(phone)
	default:
		t.Contact = role + " · " + maskPhone(phone)
	}
	t.Clinical = t.Kind == "clinical_complaint"
	t.CreatedAt, t.UpdatedAt = t.CreatedAt.UTC(), t.UpdatedAt.UTC()
	if t.LastAt != nil {
		v := t.LastAt.UTC()
		t.LastAt = &v
	}
	return &t, nil
}

// Tickets lists support tickets, open ones first, oldest first. filter is
// all, refunds, complaints (both kinds) or tech; status narrows it further.
func (s *Service) Tickets(ctx context.Context, filter, status string) ([]*TicketRow, error) {
	kinds := map[string][]string{
		"":           nil,
		"all":        nil,
		"refunds":    {"refund"},
		"complaints": {"complaint", "clinical_complaint"},
		"tech":       {"tech"},
	}
	ks, ok := kinds[filter]
	if !ok {
		return nil, bad("bad_filter", "Choose all, refunds, complaints or tech.")
	}
	switch status {
	case "", "open", "waiting", "escalated", "resolved":
	default:
		return nil, bad("bad_status", "Choose open, waiting, escalated or resolved.")
	}
	rows, err := s.db.Query(ctx, `SELECT `+ticketCols+ticketFrom+`
		WHERE ($1::text[] IS NULL OR t.kind::text = ANY($1))
		  AND (CASE WHEN $2 = '' THEN t.status <> 'resolved' ELSE t.status::text = $2 END)
		ORDER BY t.kind = 'clinical_complaint' DESC, t.created_at LIMIT 200`, ks, status)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []*TicketRow{}
	for rows.Next() {
		t, err := scanTicket(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, t)
	}
	return out, rows.Err()
}

type TicketMessage struct {
	ID       int64     `json:"id"`
	From     string    `json:"from"` // the person's name, or the admin's
	Staff    bool      `json:"from_staff"`
	Body     string    `json:"body"`
	Internal bool      `json:"internal"` // a note between admins, never shown to the person
	At       time.Time `json:"at"`
}

type Fact struct {
	Label string `json:"label"`
	Value string `json:"value"`
}

type TicketDetail struct {
	TicketRow
	Facts     []Fact          `json:"facts"`
	PaymentID *string         `json:"payment_id"`
	PriceKobo *int64          `json:"price_kobo"` // what the payment was, for refund choices
	Refunds   []*Refund       `json:"refunds"`
	Messages  []TicketMessage `json:"messages"`
	// SecondAdminOver is the amount above which a refund needs a second admin.
	SecondAdminOver int64 `json:"second_admin_over_kobo"`
}

// Ticket opens one ticket with its facts and messages. Opening it is logged.
func (s *Service) Ticket(ctx context.Context, adminID, id string, ip netip.Addr) (*TicketDetail, error) {
	if !isUUID(id) {
		return nil, errNotFound
	}
	t, err := scanTicket(s.db.QueryRow(ctx, `SELECT `+ticketCols+ticketFrom+` WHERE t.id = $1`, id))
	if err != nil {
		return nil, notFound(err)
	}
	out := &TicketDetail{TicketRow: *t, Facts: []Fact{}, Refunds: []*Refund{}, SecondAdminOver: secondAdminOver}

	var consultID, paymentID, patientID *string
	if err := s.db.QueryRow(ctx, `SELECT t.consult_id, coalesce(t.payment_id,
			(SELECT p.id FROM payments p WHERE p.consult_id = t.consult_id AND p.status <> 'pending' ORDER BY p.paid_at DESC NULLS LAST LIMIT 1)),
			coalesce((SELECT c.patient_id FROM consults c WHERE c.id = t.consult_id), (SELECT pt.id FROM patients pt WHERE pt.user_id = t.user_id))
		FROM support_tickets t WHERE t.id = $1`, id).Scan(&consultID, &paymentID, &patientID); err != nil {
		return nil, err
	}
	out.PaymentID = paymentID
	if paymentID != nil {
		var amount int64
		var method, status string
		var paidWith *string
		if err := s.db.QueryRow(ctx, `SELECT amount_kobo, method::text, status::text, paid_with FROM payments WHERE id = $1`, *paymentID).
			Scan(&amount, &method, &status, &paidWith); err != nil {
			return nil, err
		}
		out.PriceKobo = &amount
		v := naira(amount) + " · " + method
		if paidWith != nil {
			v = naira(amount) + " · " + *paidWith
		}
		out.Facts = append(out.Facts, Fact{"Paid", v})
		if status != "paid" {
			out.Facts = append(out.Facts, Fact{"Payment", status})
		}
		if out.Refunds, err = s.refunds(ctx, `r.payment_id = $1`, *paymentID); err != nil {
			return nil, err
		}
	}
	if consultID != nil {
		var start time.Time
		var mode, status, doctor string
		var began, ended *time.Time
		if err := s.db.QueryRow(ctx, `SELECT lower(c.during), c.mode::text, c.status::text, d.title || ' ' || d.full_name, c.started_at, c.ended_at
			FROM consults c JOIN doctors d ON d.user_id = c.doctor_id WHERE c.id = $1`, *consultID).
			Scan(&start, &mode, &status, &doctor, &began, &ended); err != nil {
			return nil, err
		}
		out.Facts = append(out.Facts,
			Fact{"Consult", start.In(lagos).Format("2 Jan") + " · " + mode},
			Fact{"Doctor", doctor},
			Fact{"Status", status})
		switch {
		case began == nil:
			out.Facts = append(out.Facts, Fact{"Doctor joined", "No"})
		case ended != nil:
			d := ended.Sub(*began).Round(time.Second)
			out.Facts = append(out.Facts, Fact{"Call length", fmt.Sprintf("%d min %d s", int(d.Minutes()), int(d.Seconds())%60)})
		}
		var stars *int
		_ = s.db.QueryRow(ctx, `SELECT stars FROM ratings WHERE consult_id = $1`, *consultID).Scan(&stars)
		if stars != nil {
			out.Facts = append(out.Facts, Fact{"Rating", fmt.Sprintf("%d of 5", *stars)})
		}
	}

	rows, err := s.db.Query(ctx, `
		SELECT m.id, coalesce(nullif(u.display_name, ''), d.title || ' ' || d.full_name, nullif(pt.full_name, ''), 'Navid user'),
		       u.role = 'admin', m.body, m.internal, m.created_at
		FROM ticket_messages m JOIN users u ON u.id = m.author_id
		LEFT JOIN doctors d ON d.user_id = u.id LEFT JOIN patients pt ON pt.user_id = u.id
		WHERE m.ticket_id = $1 ORDER BY m.id`, id)
	if err != nil {
		return nil, err
	}
	out.Messages, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (TicketMessage, error) {
		var m TicketMessage
		err := r.Scan(&m.ID, &m.From, &m.Staff, &m.Body, &m.Internal, &m.At)
		m.At = m.At.UTC()
		return m, err
	})
	if err != nil {
		return nil, err
	}
	pid := ""
	if patientID != nil {
		pid = *patientID
	}
	if err := logAccess(ctx, s.db, adminID, pid, "support", "view", "ticket", id, ip, ""); err != nil {
		return nil, err
	}
	return out, nil
}

// cardAsk catches replies that ask for card details. Support never does.
var cardAsk = regexp.MustCompile(`(?i)\b(cvv|cvc|card\s*number|card\s*no|expiry\s*date|card\s*pin|atm\s*pin)\b|\b\d{4}[ -]?\d{4}[ -]?\d{4}[ -]?\d{1,7}\b`)

type ReplyInput struct {
	Body     string `json:"body"`
	Internal bool   `json:"internal"`
}

// Reply adds a message to a ticket. A reply to the person sets the ticket
// to waiting and tells them; an internal note does neither.
func (s *Service) Reply(ctx context.Context, adminID, id string, in ReplyInput, ip netip.Addr) (*TicketMessage, error) {
	if !isUUID(id) {
		return nil, errNotFound
	}
	body := clean(in.Body, 4000)
	if body == "" {
		return nil, bad("body_required", "Write a reply first.")
	}
	if !in.Internal && cardAsk.MatchString(body) {
		return nil, bad("no_card_details", "Never ask for or send card details, PINs or codes. Take that part out.")
	}
	var m TicketMessage
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var userID, subject string
		var number int64
		var patientID *string
		if err := tx.QueryRow(ctx, `SELECT t.user_id, t.subject, t.number, (SELECT pt.id FROM patients pt WHERE pt.user_id = t.user_id)
			FROM support_tickets t WHERE t.id = $1 FOR UPDATE`, id).Scan(&userID, &subject, &number, &patientID); err != nil {
			return notFound(err)
		}
		now := s.now()
		if err := tx.QueryRow(ctx, `INSERT INTO ticket_messages (ticket_id, author_id, body, internal, created_at)
			VALUES ($1, $2, $3, $4, $5) RETURNING id`, id, adminID, body, in.Internal, now).Scan(&m.ID); err != nil {
			return err
		}
		name, err := adminName(ctx, tx, adminID)
		if err != nil {
			return err
		}
		m.From, m.Staff, m.Body, m.Internal, m.At = name, true, body, in.Internal, now.UTC()
		if !in.Internal {
			if _, err := tx.Exec(ctx, `UPDATE support_tickets SET status = CASE WHEN status = 'escalated' THEN status ELSE 'waiting' END,
				assigned_to = coalesce(assigned_to, $2) WHERE id = $1`, id, adminID); err != nil {
				return err
			}
			if _, err := notify.Add(ctx, tx, userID, notify.Notice{
				Kind: notify.KindAccount, Title: fmt.Sprintf("Navid support replied · #%d", number),
				Body:  "About “" + subject + "”. Open the app to read it.",
				Route: "/support/" + id, Data: map[string]string{"ticket_id": id},
				DedupeKey: fmt.Sprintf("ticket-reply:%d", m.ID),
			}); err != nil {
				return err
			}
		}
		pid := ""
		if patientID != nil {
			pid = *patientID
		}
		return logAccess(ctx, tx, adminID, pid, "support", "change", "ticket", id, ip, "")
	})
	if err != nil {
		return nil, err
	}
	return &m, nil
}

type TicketChange struct {
	Status     *string `json:"status"`
	Kind       *string `json:"kind"`
	AssignToMe bool    `json:"assign_to_me"`
	Unassign   bool    `json:"unassign"`
}

// UpdateTicket changes a ticket's status, kind or owner. A clinical
// complaint goes to the medical director: it is escalated and can't be set
// back to open or waiting by support.
func (s *Service) UpdateTicket(ctx context.Context, adminID, id string, in TicketChange, ip netip.Addr) (*TicketRow, error) {
	if !isUUID(id) {
		return nil, errNotFound
	}
	if in.AssignToMe && in.Unassign {
		return nil, bad("bad_assign", "Choose assign or unassign, not both.")
	}
	var out *TicketRow
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var kind, status string
		var assigned *string
		if err := tx.QueryRow(ctx, `SELECT kind::text, status::text, assigned_to FROM support_tickets WHERE id = $1 FOR UPDATE`, id).
			Scan(&kind, &status, &assigned); err != nil {
			return notFound(err)
		}
		if in.Kind != nil {
			switch *in.Kind {
			case "refund", "complaint", "clinical_complaint", "tech":
				kind = *in.Kind
			default:
				return bad("bad_kind", "Choose refund, complaint, clinical complaint or tech.")
			}
			if kind == "clinical_complaint" && status != "resolved" {
				status = "escalated"
			}
		}
		if in.Status != nil {
			switch *in.Status {
			case "open", "waiting", "escalated", "resolved":
			default:
				return bad("bad_status", "Choose open, waiting, escalated or resolved.")
			}
			if kind == "clinical_complaint" && (*in.Status == "open" || *in.Status == "waiting") {
				return conflict("clinical_escalated", "Clinical complaints go to the medical director and stay escalated until resolved.")
			}
			status = *in.Status
		}
		switch {
		case in.AssignToMe:
			assigned = &adminID
		case in.Unassign:
			assigned = nil
		}
		if _, err := tx.Exec(ctx, `UPDATE support_tickets SET kind = $2, status = $3, assigned_to = $4 WHERE id = $1`,
			id, kind, status, assigned); err != nil {
			return err
		}
		if err := logAccess(ctx, tx, adminID, "", "support", "change", "ticket", id, ip, status); err != nil {
			return err
		}
		var err error
		out, err = scanTicket(tx.QueryRow(ctx, `SELECT `+ticketCols+ticketFrom+` WHERE t.id = $1`, id))
		return err
	})
	return out, err
}

// naira formats kobo as "₦12,000" (or "₦12,000.50").
func naira(kobo int64) string {
	n := kobo / 100
	s := fmt.Sprint(n)
	var b []byte
	for i := range len(s) {
		if i > 0 && (len(s)-i)%3 == 0 {
			b = append(b, ',')
		}
		b = append(b, s[i])
	}
	out := "₦" + string(b)
	if k := kobo % 100; k != 0 {
		out += fmt.Sprintf(".%02d", k)
	}
	return out
}
