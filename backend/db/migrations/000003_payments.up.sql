-- What a payment needs while it's open, and what the receipt shows after.
ALTER TABLE payments
  ADD COLUMN access_code       text,         -- Paystack sheet (card, transfer)
  ADD COLUMN authorization_url text,
  ADD COLUMN ussd_code         text,         -- e.g. *737*000*1234#
  ADD COLUMN ussd_bank         text,
  ADD COLUMN paid_with         text,         -- "Visa •••• 4081", never the card number
  ADD COLUMN failure_reason    text,
  ADD COLUMN checked_at        timestamptz;  -- last status check with Paystack

CREATE INDEX payments_payer ON payments (payer_id, created_at DESC);

-- Approved refunds not yet sent to Paystack.
CREATE INDEX refunds_to_send ON refunds (created_at) WHERE status = 'approved' AND provider_ref IS NULL;
CREATE INDEX refunds_payment ON refunds (payment_id);
