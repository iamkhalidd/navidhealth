DROP TABLE IF EXISTS auth_challenges;

ALTER TABLE sessions
  DROP COLUMN IF EXISTS previous_token_hash,
  DROP COLUMN IF EXISTS rotated_at;

ALTER TABLE users
  DROP COLUMN IF EXISTS failed_logins,
  DROP COLUMN IF EXISTS locked_until,
  DROP COLUMN IF EXISTS totp_enabled_at,
  DROP COLUMN IF EXISTS totp_last_step;
