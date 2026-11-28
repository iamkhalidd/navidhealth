// Package payments takes payment for consults through Paystack (card, bank
// transfer, USSD), confirms bookings when money arrives, and sends refunds.
// Card numbers never reach us; Paystack's sheet collects them.
package payments

import (
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"log/slog"
	"math/big"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/navid/backend/internal/notify"
	"github.com/navid/backend/internal/platform/httpx"
	"github.com/navid/backend/internal/realtime"
)

const (
	payWindow        = 15 * time.Minute // a hold is kept this long once paying starts
	checkEvery       = 5 * time.Second  // least time between status checks with Paystack
	ServiceFeeKobo   = 50_000           // part of every consult price
	vatBasisPoints   = 750              // 7.5% VAT, included in the service fee
	AutoRefundLimit  = 2_000_000        // ₦20,000: bigger refunds wait for two admins
	refundBatch      = 20
	providerPaystack = "paystack"
)

// SMSSender is the auth package's SMS interface, repeated so this package
// doesn't depend on auth.
type SMSSender interface {
	Send(ctx context.Context, phone, text string) error
}

type Config struct {
	Gateway     Gateway
	SMS         SMSSender // receipts; nil sends none
	CallbackURL string    // where Paystack's web page returns to, optional
	EmailDomain string    // Paystack needs an email; phone-only patients get <id>@this
	Now         func() time.Time
}

type Service struct {
	db  *pgxpool.Pool
	cfg Config
	now func() time.Time
}

func New(db *pgxpool.Pool, cfg Config) *Service {
	now := cfg.Now
	if now == nil {
		now = time.Now
	}
	if cfg.EmailDomain == "" {
		cfg.EmailDomain = "payers.navid.invalid"
	}
	return &Service{db: db, cfg: cfg, now: func() time.Time { return now().UTC() }}
}

func e(status int, code, msg string) *httpx.Error { return httpx.NewError(status, code, msg) }

var (
	errConsultGone  = e(http.StatusNotFound, "not_found", "We couldn't find that consult.")
	errPaymentGone  = e(http.StatusNotFound, "not_found", "We couldn't find that payment.")
	errBadMethod    = e(http.StatusBadRequest, "bad_method", "Choose card, bank transfer or USSD.")
	errBadBank      = e(http.StatusBadRequest, "bank_not_supported", "USSD isn't available for that bank. Try card or bank transfer.")
	errHoldGone     = e(http.StatusConflict, "hold_expired", "Your slot was released. Please pick a time again.")
	errAlreadyPaid  = e(http.StatusConflict, "already_paid", "This consult is already paid for.")
	errNotPayable   = e(http.StatusConflict, "not_payable", "This consult can't be paid for any more.")
	errProviderDown = e(http.StatusBadGateway, "payment_unavailable", "Payments aren't going through right now. Please try again in a minute.")
	errNoReceipt    = e(http.StatusConflict, "not_paid", "There's no receipt until the payment goes through.")
	errBadSignature = e(http.StatusUnauthorized, "bad_signature", "Signature check failed.")
)

// USSD banks Paystack supports, keyed by the code the app sends.
var ussdBanks = map[string]string{
	"737": "GTBank",
	"919": "UBA",
	"822": "Sterling Bank",
	"966": "Zenith Bank",
}

// ---------- views ----------

type Payment struct {
	ID               string     `json:"id"`
	ConsultID        string     `json:"consult_id"`
	Reference        string     `json:"reference"`
	Method           string     `json:"method"`
	Status           string     `json:"status"`
	AmountKobo       int64      `json:"amount_kobo"`
	AccessCode       *string    `json:"access_code"`
	AuthorizationURL *string    `json:"authorization_url"`
	USSDCode         *string    `json:"ussd_code"`
	USSDBank         *string    `json:"ussd_bank"`
	PaidWith         *string    `json:"paid_with"`
	PaidAt           *time.Time `json:"paid_at"`
	FailureReason    *string    `json:"failure_reason"`
	ConsultStatus    string     `json:"consult_status"`
	PayBy            *time.Time `json:"pay_by"` // hold end while unpaid
	CreatedAt        time.Time  `json:"created_at"`

	checkedAt *time.Time
}

const paymentSelect = `
	SELECT p.id, p.consult_id, p.reference, p.method::text, p.status::text, p.amount_kobo, p.access_code,
	       p.authorization_url, p.ussd_code, p.ussd_bank, p.paid_with, p.paid_at, p.failure_reason,
	       c.status::text, c.hold_expires_at, p.created_at, p.checked_at
	FROM payments p JOIN consults c ON c.id = p.consult_id`

func scanPayment(row pgx.Row, now time.Time) (*Payment, error) {
	var p Payment
	err := row.Scan(&p.ID, &p.ConsultID, &p.Reference, &p.Method, &p.Status, &p.AmountKobo, &p.AccessCode,
		&p.AuthorizationURL, &p.USSDCode, &p.USSDBank, &p.PaidWith, &p.PaidAt, &p.FailureReason,
		&p.ConsultStatus, &p.PayBy, &p.CreatedAt, &p.checkedAt)
	if err != nil {
		return nil, err
	}
	if p.ConsultStatus == "held" && p.PayBy != nil && !now.Before(*p.PayBy) {
		p.ConsultStatus = "expired"
	}
	if p.ConsultStatus != "held" {
		p.PayBy = nil
	}
	p.CreatedAt = p.CreatedAt.UTC()
	for _, t := range []**time.Time{&p.PaidAt, &p.PayBy} {
		if *t != nil {
			u := (**t).UTC()
			*t = &u
		}
	}
	return &p, nil
}

func (s *Service) payment(ctx context.Context, q interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}, userID, id string) (*Payment, error) {
	if !uuidRE(id) {
		return nil, errPaymentGone
	}
	p, err := scanPayment(q.QueryRow(ctx, paymentSelect+` WHERE p.id = $1 AND p.payer_id = $2`, id, userID), s.now())
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, errPaymentGone
	}
	return p, err
}

// ---------- start ----------

type StartInput struct {
	Method string `json:"method"` // card, transfer, ussd
	Bank   string `json:"bank"`   // USSD only: 737, 919, 822, 966
}

// Start opens a payment for a held consult. Asking again with the same method
// while it's open returns the same payment, so app retries are safe.
func (s *Service) Start(ctx context.Context, userID, consultID string, in StartInput) (*Payment, bool, error) {
	var channel string
	switch in.Method {
	case "card":
		channel = "card"
	case "transfer":
		channel = "bank_transfer"
	case "ussd":
		if ussdBanks[in.Bank] == "" {
			return nil, false, errBadBank
		}
	default:
		return nil, false, errBadMethod
	}
	if in.Method != "ussd" {
		in.Bank = ""
	}
	if !uuidRE(consultID) {
		return nil, false, errConsultGone
	}
	now := s.now()

	var (
		payID, ref, email string
		amount            int64
		reuse             bool
	)
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		var status, navidID string
		var hold *time.Time
		var userEmail *string
		err := tx.QueryRow(ctx, `
			SELECT c.status::text, c.hold_expires_at, c.price_kobo, p.navid_id, u.email
			FROM consults c JOIN patients p ON p.id = c.patient_id JOIN users u ON u.id = c.booked_by
			WHERE c.id = $1 AND c.booked_by = $2 FOR UPDATE OF c`, consultID, userID).
			Scan(&status, &hold, &amount, &navidID, &userEmail)
		if errors.Is(err, pgx.ErrNoRows) {
			return errConsultGone
		}
		if err != nil {
			return err
		}
		var paid bool
		if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM payments WHERE consult_id = $1 AND status IN ('paid', 'partly_refunded'))`,
			consultID).Scan(&paid); err != nil {
			return err
		}
		switch {
		case paid || status == "booked":
			return errAlreadyPaid
		case status == "held" && hold != nil && hold.After(now):
		case status == "held" || status == "expired":
			return errHoldGone
		default:
			return errNotPayable
		}

		err = tx.QueryRow(ctx, `
			SELECT id FROM payments
			WHERE consult_id = $1 AND payer_id = $2 AND status = 'pending' AND method = $3::pay_method
			  AND coalesce(ussd_bank, '') = $4 AND (access_code IS NOT NULL OR ussd_code IS NOT NULL)
			ORDER BY created_at DESC LIMIT 1`, consultID, userID, in.Method, in.Bank).Scan(&payID)
		if err == nil {
			reuse = true
			return nil
		}
		if !errors.Is(err, pgx.ErrNoRows) {
			return err
		}

		// Paying takes a few minutes (bank apps, USSD), so the hold stretches.
		if _, err := tx.Exec(ctx, `UPDATE consults SET hold_expires_at = greatest(hold_expires_at, $2) WHERE id = $1`,
			consultID, now.Add(payWindow)); err != nil {
			return err
		}
		ref = newReference()
		email = strings.ToLower(navidID) + "@" + s.cfg.EmailDomain
		if userEmail != nil && *userEmail != "" {
			email = *userEmail
		}
		return tx.QueryRow(ctx, `
			INSERT INTO payments (consult_id, payer_id, method, status, amount_kobo, reference, provider, ussd_bank, created_at, updated_at)
			VALUES ($1, $2, $3::pay_method, 'pending', $4, $5, $6, NULLIF($7, ''), $8, $8) RETURNING id`,
			consultID, userID, in.Method, amount, ref, providerPaystack, in.Bank, now).Scan(&payID)
	})
	if err != nil {
		return nil, false, err
	}
	if reuse {
		p, err := s.payment(ctx, s.db, userID, payID)
		return p, false, err
	}

	// Talk to Paystack outside the transaction: it's a network call.
	req := InitRequest{Reference: ref, Email: email, AmountKobo: amount, Channel: channel,
		CallbackURL: s.cfg.CallbackURL, ConsultID: consultID}
	var access, authURL, ussd *string
	if in.Method == "ussd" {
		code, err := s.cfg.Gateway.ChargeUSSD(ctx, req, in.Bank)
		if err != nil {
			return nil, false, s.startFailed(ctx, payID, err)
		}
		ussd = &code
	} else {
		co, err := s.cfg.Gateway.Initialize(ctx, req)
		if err != nil {
			return nil, false, s.startFailed(ctx, payID, err)
		}
		access, authURL = &co.AccessCode, &co.AuthorizationURL
	}
	if _, err := s.db.Exec(ctx, `UPDATE payments SET access_code = $2, authorization_url = NULLIF($3, ''), ussd_code = $4 WHERE id = $1`,
		payID, access, deref(authURL), ussd); err != nil {
		return nil, false, err
	}
	p, err := s.payment(ctx, s.db, userID, payID)
	return p, true, err
}

func (s *Service) startFailed(ctx context.Context, payID string, cause error) error {
	slog.WarnContext(ctx, "payment start failed", "payment_id", payID, "err", cause)
	_, _ = s.db.Exec(ctx, `UPDATE payments SET status = 'failed', failure_reason = 'Could not reach the payment provider' WHERE id = $1`, payID)
	return errProviderDown
}

// ---------- status ----------

// Get returns a payment. While it's pending it asks Paystack (at most every
// 5 s), so the app's polling works even if a webhook is slow.
func (s *Service) Get(ctx context.Context, userID, id string) (*Payment, error) {
	p, err := s.payment(ctx, s.db, userID, id)
	if err != nil {
		return nil, err
	}
	now := s.now()
	if p.Status != "pending" || (p.AccessCode == nil && p.USSDCode == nil) {
		return p, nil
	}
	if p.checkedAt != nil && now.Sub(*p.checkedAt) < checkEvery {
		return p, nil
	}
	if _, err := s.db.Exec(ctx, `UPDATE payments SET checked_at = $2 WHERE id = $1`, p.ID, now); err != nil {
		return nil, err
	}
	txn, err := s.cfg.Gateway.Verify(ctx, p.Reference)
	if err != nil {
		slog.WarnContext(ctx, "payment check failed", "payment_id", p.ID, "err", err)
		return p, nil // keep polling; the webhook may still come
	}
	if err := s.apply(ctx, txn); err != nil {
		return nil, err
	}
	return s.payment(ctx, s.db, userID, id)
}

// List shows the user's payments, newest first.
func (s *Service) List(ctx context.Context, userID string) ([]*Payment, error) {
	rows, err := s.db.Query(ctx, paymentSelect+` WHERE p.payer_id = $1 AND (p.status <> 'pending' OR p.created_at > $2)
		ORDER BY p.created_at DESC LIMIT 100`, userID, s.now().Add(-payWindow))
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []*Payment{}
	now := s.now()
	for rows.Next() {
		p, err := scanPayment(rows, now)
		if err != nil {
			return nil, err
		}
		out = append(out, p)
	}
	return out, rows.Err()
}

// ---------- confirming ----------

// apply records what Paystack says about a transaction. Safe to call any
// number of times: only the first success counts.
func (s *Service) apply(ctx context.Context, txn *Txn) error {
	switch txn.Status {
	case "success":
	case "failed", "reversed":
		_, err := s.db.Exec(ctx, `UPDATE payments SET status = 'failed', failure_reason = $2 WHERE reference = $1 AND status = 'pending'`,
			txn.Reference, "The bank declined the payment")
		return err
	default:
		return nil // still going: abandoned sheets can be reopened, USSD may be dialled late
	}

	var receipt *receiptSMS
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		var payID, consultID, payer string
		var amount int64
		var status string
		err := tx.QueryRow(ctx, `SELECT id, consult_id, payer_id, amount_kobo, status::text FROM payments WHERE reference = $1 FOR UPDATE`,
			txn.Reference).Scan(&payID, &consultID, &payer, &amount, &status)
		if errors.Is(err, pgx.ErrNoRows) {
			slog.WarnContext(ctx, "payment for unknown reference", "reference", txn.Reference)
			return nil
		}
		if err != nil {
			return err
		}
		if status != "pending" && status != "failed" {
			return nil // already handled
		}
		now := s.now()
		if txn.AmountKobo != amount || !strings.EqualFold(txn.Currency, "NGN") {
			slog.ErrorContext(ctx, "payment amount mismatch", "payment_id", payID, "want", amount, "got", txn.AmountKobo, "currency", txn.Currency)
			_, err := tx.Exec(ctx, `UPDATE payments SET status = 'failed', failure_reason = 'Amount did not match' WHERE id = $1`, payID)
			return err
		}
		paidAt := now
		if txn.PaidAt != nil {
			paidAt = txn.PaidAt.UTC()
		}
		if _, err := tx.Exec(ctx, `
			UPDATE payments SET status = 'paid', paid_at = $2, provider_ref = $3, fee_kobo = $4, paid_with = $5, failure_reason = NULL
			WHERE id = $1`, payID, paidAt, nullIfEmpty(txn.ID), txn.FeesKobo, paidWith(txn)); err != nil {
			return err
		}
		if err := realtime.Publish(ctx, tx, []string{payer}, realtime.PaymentUpdated,
			map[string]string{"payment_id": payID, "consult_id": consultID, "status": "paid"}); err != nil {
			return err
		}

		// Now book the slot, if it can still be had.
		var cStatus string
		var start, end time.Time
		if err := tx.QueryRow(ctx, `SELECT status::text, lower(during), upper(during) FROM consults WHERE id = $1 FOR UPDATE`,
			consultID).Scan(&cStatus, &start, &end); err != nil {
			return err
		}
		var otherPaid bool
		if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM payments WHERE consult_id = $1 AND id <> $2 AND status IN ('paid', 'partly_refunded'))`,
			consultID, payID).Scan(&otherPaid); err != nil {
			return err
		}
		refundAll := func(reason string) error {
			_, err := QueueRefund(ctx, tx, payID, amount, reason, payer, now)
			return err
		}
		if otherPaid || cStatus == "booked" {
			return refundAll("Paid twice for the same consult")
		}
		if (cStatus != "held" && cStatus != "expired") || !start.After(now) {
			return refundAll("Payment arrived after the booking had closed")
		}
		// Lapsed holds by others still count for the overlap rule until marked.
		if _, err := tx.Exec(ctx, `
			UPDATE consults SET status = 'expired' WHERE doctor_id = (SELECT doctor_id FROM consults WHERE id = $1)
			  AND id <> $1 AND status = 'held' AND hold_expires_at <= $2 AND during && tstzrange($3, $4)`,
			consultID, now, start, end); err != nil {
			return err
		}
		sp, err := tx.Begin(ctx)
		if err != nil {
			return err
		}
		_, err = sp.Exec(ctx, `UPDATE consults SET status = 'booked', hold_expires_at = NULL WHERE id = $1`, consultID)
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23P01" {
			_ = sp.Rollback(ctx)
			if _, err := tx.Exec(ctx, `UPDATE consults SET status = 'expired' WHERE id = $1`, consultID); err != nil {
				return err
			}
			return refundAll("The slot was taken before payment arrived")
		}
		if err != nil {
			return err
		}
		if err := sp.Commit(ctx); err != nil {
			return err
		}
		if err := announceBooked(ctx, tx, consultID); err != nil {
			return err
		}
		receipt, err = s.receiptText(ctx, tx, payID)
		return err
	})
	if err == nil && receipt != nil && s.cfg.SMS != nil {
		go func(r receiptSMS) {
			ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
			defer cancel()
			if err := s.cfg.SMS.Send(ctx, r.phone, r.text); err != nil {
				slog.Warn("receipt SMS failed", "err", err)
			}
		}(*receipt)
	}
	return err
}

func paidWith(t *Txn) string {
	switch t.Channel {
	case "card":
		brand := strings.TrimSpace(t.CardType)
		if brand == "" {
			brand = "Card"
		} else {
			brand = strings.ToUpper(brand[:1]) + brand[1:]
		}
		if t.Last4 != "" {
			return brand + " •••• " + t.Last4
		}
		return brand
	case "bank_transfer", "bank":
		return "Bank transfer"
	case "ussd":
		if t.Bank != "" {
			return "USSD · " + t.Bank
		}
		return "USSD"
	case "":
		return "Paystack"
	}
	return strings.ToUpper(t.Channel[:1]) + t.Channel[1:]
}

// ---------- refunds ----------

// QueueRefund records a refund against a payment, capped at what's left of
// it. Up to ₦20,000 is approved at once and sent by the refund worker;
// more waits for two admins. Returns the amount queued.
func QueueRefund(ctx context.Context, tx pgx.Tx, paymentID string, amountKobo int64, reason, requestedBy string, now time.Time) (int64, error) {
	var paid, already int64
	if err := tx.QueryRow(ctx, `
		SELECT p.amount_kobo, coalesce((SELECT sum(r.amount_kobo) FROM refunds r WHERE r.payment_id = p.id AND r.status <> 'rejected'), 0)
		FROM payments p WHERE p.id = $1 FOR UPDATE OF p`, paymentID).Scan(&paid, &already); err != nil {
		return 0, err
	}
	amountKobo = min(amountKobo, paid-already)
	if amountKobo <= 0 {
		return 0, nil
	}
	status := "approved"
	if amountKobo > AutoRefundLimit {
		status = "requested"
	}
	_, err := tx.Exec(ctx, `
		INSERT INTO refunds (payment_id, amount_kobo, reason, status, requested_by, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $5, $6, $6)`, paymentID, amountKobo, reason, status, requestedBy, now)
	return amountKobo, err
}

// QueueConsultRefund spreads a refund over a consult's paid payments.
func QueueConsultRefund(ctx context.Context, tx pgx.Tx, consultID string, amountKobo int64, reason, requestedBy string, now time.Time) (int64, error) {
	rows, err := tx.Query(ctx, `SELECT id FROM payments WHERE consult_id = $1 AND status IN ('paid', 'partly_refunded') ORDER BY paid_at`, consultID)
	if err != nil {
		return 0, err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		return 0, err
	}
	var total int64
	for _, id := range ids {
		if amountKobo-total <= 0 {
			break
		}
		n, err := QueueRefund(ctx, tx, id, amountKobo-total, reason, requestedBy, now)
		if err != nil {
			return total, err
		}
		total += n
	}
	return total, nil
}

// SendRefunds sends approved refunds to Paystack. Run it on a timer.
func (s *Service) SendRefunds(ctx context.Context) (int, error) {
	sent := 0
	for range refundBatch {
		done, err := s.sendOneRefund(ctx)
		if err != nil || !done {
			return sent, err
		}
		sent++
	}
	return sent, nil
}

func (s *Service) sendOneRefund(ctx context.Context) (bool, error) {
	found := false
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		var id, ref string
		var amount int64
		err := tx.QueryRow(ctx, `
			SELECT r.id, p.reference, r.amount_kobo FROM refunds r JOIN payments p ON p.id = r.payment_id
			WHERE r.status = 'approved' AND r.provider_ref IS NULL
			ORDER BY r.created_at LIMIT 1 FOR UPDATE OF r SKIP LOCKED`).Scan(&id, &ref, &amount)
		if errors.Is(err, pgx.ErrNoRows) {
			return nil
		}
		if err != nil {
			return err
		}
		found = true
		// The row stays locked during the call so two workers can't send it twice.
		pid, err := s.cfg.Gateway.Refund(ctx, ref, amount)
		if err != nil {
			return fmt.Errorf("refund %s: %w", id, err)
		}
		_, err = tx.Exec(ctx, `UPDATE refunds SET provider_ref = $2 WHERE id = $1`, id, pid)
		return err
	})
	return found, err
}

// refundDone records Paystack's final word on a refund.
func (s *Service) refundDone(ctx context.Context, providerRef, txnRef string, ok bool) error {
	return pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		var id, payID string
		err := tx.QueryRow(ctx, `
			SELECT r.id, r.payment_id FROM refunds r JOIN payments p ON p.id = r.payment_id
			WHERE r.status = 'approved' AND (r.provider_ref = $1 OR ($1 = '' AND p.reference = $2 AND r.provider_ref IS NOT NULL))
			ORDER BY r.created_at LIMIT 1 FOR UPDATE OF r`, providerRef, txnRef).Scan(&id, &payID)
		if errors.Is(err, pgx.ErrNoRows) {
			slog.WarnContext(ctx, "refund webhook for unknown refund", "provider_ref", providerRef, "reference", txnRef)
			return nil
		}
		if err != nil {
			return err
		}
		if !ok {
			// Back to the admins (support screen) to sort out by hand.
			_, err := tx.Exec(ctx, `UPDATE refunds SET status = 'requested', provider_ref = NULL WHERE id = $1`, id)
			slog.ErrorContext(ctx, "refund failed at provider", "refund_id", id)
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE refunds SET status = 'paid' WHERE id = $1`, id); err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `
			UPDATE payments p SET status = CASE WHEN r.total >= p.amount_kobo THEN 'refunded'::pay_status ELSE 'partly_refunded'::pay_status END
			FROM (SELECT coalesce(sum(amount_kobo), 0) AS total FROM refunds WHERE payment_id = $1 AND status = 'paid') r
			WHERE p.id = $1`, payID)
		return err
	})
}

// ---------- helpers ----------

const refChars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

func newReference() string {
	b := make([]byte, 10)
	for i := range b {
		n, _ := rand.Int(rand.Reader, big.NewInt(int64(len(refChars))))
		b[i] = refChars[n.Int64()]
	}
	return "NVP-" + string(b)
}

func uuidRE(s string) bool {
	if len(s) != 36 {
		return false
	}
	for i, c := range s {
		switch i {
		case 8, 13, 18, 23:
			if c != '-' {
				return false
			}
		default:
			if !strings.ContainsRune("0123456789abcdefABCDEF", c) {
				return false
			}
		}
	}
	return true
}

func deref(p *string) string {
	if p == nil {
		return ""
	}
	return *p
}

func nullIfEmpty(v string) *string {
	if v == "" {
		return nil
	}
	return &v
}

// announceBooked tells the patient side and the doctor that a slot is booked.
func announceBooked(ctx context.Context, tx pgx.Tx, consultID string) error {
	var doctor, booker, doctorName, patientName string
	var patientUser *string
	var start time.Time
	if err := tx.QueryRow(ctx, `
		SELECT c.doctor_id, c.booked_by, p.user_id, d.title || ' ' || d.full_name, p.full_name, lower(c.during)
		FROM consults c JOIN patients p ON p.id = c.patient_id JOIN doctors d ON d.user_id = c.doctor_id WHERE c.id = $1`,
		consultID).Scan(&doctor, &booker, &patientUser, &doctorName, &patientName, &start); err != nil {
		return err
	}
	// Times are shown in Lagos time; the app shows the exact slot.
	when := start.In(lagos).Format("Mon 2 Jan, 3:04 PM")
	side := []string{booker}
	if patientUser != nil && *patientUser != booker {
		side = append(side, *patientUser)
	}
	for _, u := range side {
		if _, err := notify.Add(ctx, tx, u, notify.Notice{
			Kind: notify.KindConsult, Title: "Visit booked", Body: "With " + doctorName + ", " + when + ".",
			Route: "/consult/" + consultID, Data: map[string]string{"consult_id": consultID},
			DedupeKey: "consult:" + consultID + ":booked", NoSMS: true, // the receipt SMS covers it
		}); err != nil {
			return err
		}
	}
	if _, err := notify.Add(ctx, tx, doctor, notify.Notice{
		Kind: notify.KindConsult, Title: "New booking", Body: patientName + ", " + when + ".",
		Route: "/d/consults/" + consultID, Data: map[string]string{"consult_id": consultID},
		DedupeKey: "consult:" + consultID + ":booked", NoSMS: true,
	}); err != nil {
		return err
	}
	to := []string{doctor, booker}
	if patientUser != nil {
		to = append(to, *patientUser)
	}
	if err := realtime.Publish(ctx, tx, to, realtime.ConsultStatus, map[string]string{"consult_id": consultID, "status": "booked"}); err != nil {
		return err
	}
	return realtime.Publish(ctx, tx, []string{doctor}, realtime.QueueUpdated, map[string]string{"consult_id": consultID})
}

var lagos = func() *time.Location {
	if l, err := time.LoadLocation("Africa/Lagos"); err == nil {
		return l
	}
	return time.FixedZone("WAT", 3600) // Lagos has no daylight saving
}()
