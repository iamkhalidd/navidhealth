-- Admin: suspend and reinstate doctor and patient accounts.

-- Why an account was paused, shown to admins on the account page.
ALTER TABLE users
  ADD COLUMN suspended_reason text,
  ADD COLUMN suspended_at     timestamptz;

-- Admin actions on doctor and patient accounts in the access log.
ALTER TYPE access_area ADD VALUE IF NOT EXISTS 'account';
