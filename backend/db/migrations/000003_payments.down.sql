DROP INDEX IF EXISTS refunds_payment;
DROP INDEX IF EXISTS refunds_to_send;
DROP INDEX IF EXISTS payments_payer;

ALTER TABLE payments
  DROP COLUMN IF EXISTS access_code,
  DROP COLUMN IF EXISTS authorization_url,
  DROP COLUMN IF EXISTS ussd_code,
  DROP COLUMN IF EXISTS ussd_bank,
  DROP COLUMN IF EXISTS paid_with,
  DROP COLUMN IF EXISTS failure_reason,
  DROP COLUMN IF EXISTS checked_at;
