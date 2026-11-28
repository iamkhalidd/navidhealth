package payments

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"log/slog"
)

// Webhook handles a Paystack event. The body must be the raw request body:
// the signature is over those exact bytes. Each event is handled once.
func (s *Service) Webhook(ctx context.Context, body []byte, signature string) error {
	if !s.cfg.Gateway.CheckSignature(body, signature) {
		return errBadSignature
	}
	var ev struct {
		Event string          `json:"event"`
		Data  json.RawMessage `json:"data"`
	}
	if err := json.Unmarshal(body, &ev); err != nil {
		return e(400, "bad_body", "Not a Paystack event.")
	}
	var ids struct {
		ID json.Number `json:"id"`
	}
	_ = json.Unmarshal(ev.Data, &ids)
	eventID := ev.Event + ":" + ids.ID.String()
	if ids.ID == "" {
		// No id: dedupe on the exact body, or every such event would collide.
		sum := sha256.Sum256(body)
		eventID = ev.Event + ":body:" + hex.EncodeToString(sum[:])
	}

	var seen bool
	var rowID int64
	err := s.db.QueryRow(ctx, `
		WITH ins AS (
			INSERT INTO payment_events (provider, event_id, payload) VALUES ($1, $2, $3)
			ON CONFLICT (provider, event_id) DO NOTHING RETURNING id, false AS done)
		SELECT id, done FROM ins
		UNION ALL
		SELECT id, processed_at IS NOT NULL FROM payment_events WHERE provider = $1 AND event_id = $2
		LIMIT 1`, providerPaystack, eventID, body).Scan(&rowID, &seen)
	if err != nil {
		return err
	}
	if seen {
		return nil
	}

	if err := s.handleEvent(ctx, ev.Event, ev.Data); err != nil {
		slog.ErrorContext(ctx, "webhook failed", "event", eventID, "err", err)
		return err // Paystack retries on non-200
	}
	_, err = s.db.Exec(ctx, `UPDATE payment_events SET processed_at = now() WHERE id = $1`, rowID)
	return err
}

func (s *Service) handleEvent(ctx context.Context, event string, data json.RawMessage) error {
	switch event {
	case "charge.success":
		var t paystackTxn
		if err := json.Unmarshal(data, &t); err != nil {
			return err
		}
		txn := t.txn()
		// Trust the event only as a nudge: ask Paystack directly before booking.
		verified, err := s.cfg.Gateway.Verify(ctx, txn.Reference)
		if err != nil {
			return err
		}
		return s.apply(ctx, verified)
	case "refund.processed", "refund.failed":
		var r struct {
			ID                   json.Number `json:"id"`
			TransactionReference string      `json:"transaction_reference"`
		}
		if err := json.Unmarshal(data, &r); err != nil {
			return err
		}
		return s.refundDone(ctx, r.ID.String(), r.TransactionReference, event == "refund.processed")
	}
	return nil // other events are kept but not acted on
}
