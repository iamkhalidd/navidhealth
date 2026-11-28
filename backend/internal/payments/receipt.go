package payments

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
)

var wat = time.FixedZone("WAT", 3600)

// Receipt is what the app's receipt screen shows. All money is in kobo.
type Receipt struct {
	Reference     string    `json:"reference"`
	PaidAt        time.Time `json:"paid_at"`
	Method        string    `json:"method"`
	PaidWith      *string   `json:"paid_with"`
	PatientName   string    `json:"patient_name"`
	NavidID       string    `json:"navid_id"`
	DoctorName    string    `json:"doctor_name"`
	Specialty     string    `json:"specialty"`
	Mode          string    `json:"mode"`
	StartsAt      time.Time `json:"starts_at"`
	ConsultFee    int64     `json:"consult_fee_kobo"`
	ServiceFee    int64     `json:"service_fee_kobo"` // includes VAT
	VAT           int64     `json:"vat_kobo"`
	TotalKobo     int64     `json:"total_kobo"`
	RefundedKobo  int64     `json:"refunded_kobo"`
	RefundPending int64     `json:"refund_pending_kobo"`
	Status        string    `json:"status"`
	ProcessedBy   string    `json:"processed_by"`
}

// Split a total into consult fee, service fee and the VAT inside the service fee.
func split(total int64) (consult, service, vat int64) {
	service = min(ServiceFeeKobo, total)
	consult = total - service
	// VAT is included: service = net + net×7.5%, so vat = service×75/1075, rounded.
	vat = (service*vatBasisPoints + 5_000) / (10_000 + vatBasisPoints)
	return
}

const receiptSelect = `
	SELECT p.reference, p.paid_at, p.method::text, p.paid_with, p.amount_kobo, p.status::text,
	       pt.full_name, pt.navid_id, d.title || ' ' || d.full_name, d.specialty, c.mode::text, lower(c.during),
	       coalesce((SELECT sum(amount_kobo) FROM refunds r WHERE r.payment_id = p.id AND r.status = 'paid'), 0),
	       coalesce((SELECT sum(amount_kobo) FROM refunds r WHERE r.payment_id = p.id AND r.status NOT IN ('paid', 'rejected')), 0),
	       u.phone
	FROM payments p JOIN consults c ON c.id = p.consult_id JOIN patients pt ON pt.id = c.patient_id
	JOIN doctors d ON d.user_id = c.doctor_id JOIN users u ON u.id = p.payer_id
	WHERE p.id = $1`

func scanReceipt(row pgx.Row) (*Receipt, *string, error) {
	var r Receipt
	var paidAt *time.Time
	var phone *string
	err := row.Scan(&r.Reference, &paidAt, &r.Method, &r.PaidWith, &r.TotalKobo, &r.Status,
		&r.PatientName, &r.NavidID, &r.DoctorName, &r.Specialty, &r.Mode, &r.StartsAt,
		&r.RefundedKobo, &r.RefundPending, &phone)
	if err != nil {
		return nil, nil, err
	}
	if paidAt == nil {
		return nil, nil, errNoReceipt
	}
	r.PaidAt = paidAt.UTC()
	r.StartsAt = r.StartsAt.UTC()
	r.ConsultFee, r.ServiceFee, r.VAT = split(r.TotalKobo)
	r.ProcessedBy = "Paystack"
	return &r, phone, nil
}

// Receipt returns the receipt for a paid payment.
func (s *Service) Receipt(ctx context.Context, userID, id string) (*Receipt, error) {
	if !uuidRE(id) {
		return nil, errPaymentGone
	}
	var owner string
	err := s.db.QueryRow(ctx, `SELECT payer_id FROM payments WHERE id = $1`, id).Scan(&owner)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && owner != userID) {
		return nil, errPaymentGone
	}
	if err != nil {
		return nil, err
	}
	r, _, err := scanReceipt(s.db.QueryRow(ctx, receiptSelect, id))
	return r, err
}

type receiptSMS struct{ phone, text string }

func (s *Service) receiptText(ctx context.Context, tx pgx.Tx, payID string) (*receiptSMS, error) {
	r, phone, err := scanReceipt(tx.QueryRow(ctx, receiptSelect, payID))
	if err != nil || phone == nil || *phone == "" {
		return nil, err
	}
	text := fmt.Sprintf("Navid: payment of %s received (ref %s). %s consult with %s, %s. See you then.",
		naira(r.TotalKobo), r.Reference, r.Mode, r.DoctorName, r.StartsAt.In(wat).Format("Mon 2 Jan, 3:04 PM"))
	return &receiptSMS{phone: *phone, text: text}, nil
}

func naira(kobo int64) string {
	n := kobo / 100
	s := fmt.Sprintf("%d", n)
	for i := len(s) - 3; i > 0; i -= 3 {
		s = s[:i] + "," + s[i:]
	}
	if k := kobo % 100; k != 0 {
		return fmt.Sprintf("₦%s.%02d", s, k)
	}
	return "₦" + s
}
