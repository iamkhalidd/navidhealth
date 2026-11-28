package booking

import (
	"context"
	"fmt"
	"testing"
	"time"

	"github.com/navid/backend/internal/payments"
)

// Payment flows live here because they need booking's test doctors and holds.

func payments4(t *testing.T, s *Service, clk *clock) (*payments.Service, *payments.Fake) {
	t.Helper()
	fake := payments.NewFake("whsec-test")
	return payments.New(pool, payments.Config{Gateway: fake, Now: clk.now}), fake
}

func consultStatus(t *testing.T, id string) string {
	t.Helper()
	var st string
	if err := pool.QueryRow(context.Background(), `SELECT status::text FROM consults WHERE id = $1`, id).Scan(&st); err != nil {
		t.Fatal(err)
	}
	return st
}

func TestPayAndBook(t *testing.T) {
	s, clk := setup(t)
	p, fake := payments4(t, s, clk)
	ctx := context.Background()
	doc := newDoctor(t, s, "Pay Doc "+digits(6))
	ayo, _ := newPatient(t, "Ayo Pay")
	kemi, _ := newPatient(t, "Kemi Pay")

	c, _, err := book(s, ayo, doc, "2026-11-30 10:00")
	if err != nil {
		t.Fatal(err)
	}
	// Only the booker can pay; bad methods and banks are refused.
	_, _, err = p.Start(ctx, kemi, c.ID, payments.StartInput{Method: "card"})
	wantCode(t, err, "not_found")
	_, _, err = p.Start(ctx, ayo, c.ID, payments.StartInput{Method: "cash"})
	wantCode(t, err, "bad_method")
	_, _, err = p.Start(ctx, ayo, c.ID, payments.StartInput{Method: "ussd", Bank: "901"})
	wantCode(t, err, "bank_not_supported")

	pay, created, err := p.Start(ctx, ayo, c.ID, payments.StartInput{Method: "card"})
	if err != nil || !created || pay.Status != "pending" || pay.AccessCode == nil || pay.AmountKobo != c.PriceKobo {
		t.Fatalf("start: %v %+v", err, pay)
	}
	if pay.PayBy == nil || pay.PayBy.Sub(clk.now()) != 15*time.Minute {
		t.Fatalf("hold should stretch to 15 min, got %v", pay.PayBy)
	}
	again, created, err := p.Start(ctx, ayo, c.ID, payments.StartInput{Method: "card"})
	if err != nil || created || again.ID != pay.ID {
		t.Fatalf("retry should reuse: %v %v", err, created)
	}

	// Still pending at Paystack: stays pending.
	fake.Pending = true
	got, err := p.Get(ctx, ayo, pay.ID)
	if err != nil || got.Status != "pending" {
		t.Fatalf("pending: %v %+v", err, got)
	}
	// Paid: checks are spaced 5 s apart, then it books.
	fake.Pending = false
	got, _ = p.Get(ctx, ayo, pay.ID)
	if got.Status != "pending" {
		t.Fatal("checked again too soon")
	}
	clk.add(6 * time.Second)
	got, err = p.Get(ctx, ayo, pay.ID)
	if err != nil || got.Status != "paid" || got.ConsultStatus != "booked" || got.PaidWith == nil || *got.PaidWith != "Visa •••• 4081" {
		t.Fatalf("paid: %v %+v", err, got)
	}
	_, _, err = p.Start(ctx, ayo, c.ID, payments.StartInput{Method: "transfer"})
	wantCode(t, err, "already_paid")

	r, err := p.Receipt(ctx, ayo, pay.ID)
	if err != nil || r.TotalKobo != 1_550_000 || r.ConsultFee != 1_500_000 || r.ServiceFee != 50_000 || r.VAT != 3_488 || r.PatientName != "Ayo Pay" {
		t.Fatalf("receipt: %v %+v", err, r)
	}
	if _, err := p.Receipt(ctx, kemi, pay.ID); err == nil {
		t.Fatal("someone else's receipt")
	}
	list, err := p.List(ctx, ayo)
	if err != nil || len(list) != 1 {
		t.Fatalf("list: %v %d", err, len(list))
	}

	// Cancel well ahead: full refund queued, sent, then confirmed by webhook.
	q, err := s.Cancel(ctx, ayo, c.ID, "Feeling better")
	if err != nil || q.RefundKobo != 1_550_000 {
		t.Fatalf("cancel: %v %+v", err, q)
	}
	// Other tests share the database, so look for this payment's refund only.
	if _, err := p.SendRefunds(ctx); err != nil {
		t.Fatal(err)
	}
	sent := 0
	for _, r := range fake.Refunds() {
		if r.Reference == pay.Reference && r.AmountKobo == 1_550_000 {
			sent++
		}
	}
	if sent != 1 {
		t.Fatalf("send refunds: %+v", fake.Refunds())
	}
	if n, _ := p.SendRefunds(ctx); n != 0 {
		t.Fatal("refund sent twice")
	}
	body := []byte(fmt.Sprintf(`{"event":"refund.processed","data":{"id":1,"transaction_reference":%q}}`, pay.Reference))
	if err := p.Webhook(ctx, body, "nope"); err == nil {
		t.Fatal("bad signature accepted")
	}
	// No refund id in the event: it's matched on the transaction reference.
	body = []byte(fmt.Sprintf(`{"event":"refund.processed","data":{"transaction_reference":%q}}`, pay.Reference))
	for range 2 { // duplicates are ignored
		if err := p.Webhook(ctx, body, payments.Sign("whsec-test", body)); err != nil {
			t.Fatal(err)
		}
	}
	got, _ = p.Get(ctx, ayo, pay.ID)
	if got.Status != "refunded" {
		t.Fatalf("after refund: %+v", got)
	}
}

func TestLatePaymentIsRefunded(t *testing.T) {
	s, clk := setup(t)
	p, _ := payments4(t, s, clk)
	ctx := context.Background()
	doc := newDoctor(t, s, "Late Doc "+digits(6))
	ayo, _ := newPatient(t, "Ayo Late")
	kemi, _ := newPatient(t, "Kemi Late")

	c, _, _ := book(s, ayo, doc, "2026-11-30 11:00")
	pay, _, err := p.Start(ctx, ayo, c.ID, payments.StartInput{Method: "ussd", Bank: "737"})
	if err != nil || pay.USSDCode == nil || pay.USSDBank == nil || *pay.USSDBank != "737" {
		t.Fatalf("ussd: %v %+v", err, pay)
	}
	// The hold lapses and Kemi takes the slot before Ayo's money lands.
	clk.add(16 * time.Minute)
	if _, _, err := book(s, kemi, doc, "2026-11-30 11:00"); err != nil {
		t.Fatal(err)
	}
	_, _, err = p.Start(ctx, ayo, c.ID, payments.StartInput{Method: "card"})
	wantCode(t, err, "hold_expired")

	// Money arrives by webhook: the slot is gone, so it's refunded in full.
	body := []byte(fmt.Sprintf(`{"event":"charge.success","data":{"id":991,"reference":%q,"status":"success"}}`, pay.Reference))
	if err := p.Webhook(ctx, body, payments.Sign("whsec-test", body)); err != nil {
		t.Fatal(err)
	}
	got, _ := p.Get(ctx, ayo, pay.ID)
	if got.Status != "paid" || consultStatus(t, c.ID) != "expired" {
		t.Fatalf("late: %+v %s", got, consultStatus(t, c.ID))
	}
	var amount int64
	var status string
	if err := pool.QueryRow(ctx, `SELECT amount_kobo, status::text FROM refunds WHERE payment_id = $1`, pay.ID).Scan(&amount, &status); err != nil ||
		amount != pay.AmountKobo || status != "approved" {
		t.Fatalf("refund: %v %d %s", err, amount, status)
	}
}

func TestProviderDown(t *testing.T) {
	s, clk := setup(t)
	p, fake := payments4(t, s, clk)
	ctx := context.Background()
	doc := newDoctor(t, s, "Down Doc "+digits(6))
	ayo, _ := newPatient(t, "Ayo Down")
	c, _, _ := book(s, ayo, doc, "2026-11-30 09:40")

	fake.Fail = true
	_, _, err := p.Start(ctx, ayo, c.ID, payments.StartInput{Method: "transfer"})
	wantCode(t, err, "payment_unavailable")
	fake.Fail = false
	pay, created, err := p.Start(ctx, ayo, c.ID, payments.StartInput{Method: "transfer"})
	if err != nil || !created || pay.Status != "pending" {
		t.Fatalf("after outage: %v %+v", err, pay)
	}
}
