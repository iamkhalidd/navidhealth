-- Sign-in: lockout after wrong passwords, TOTP state, refresh-token rotation,
-- and the second step of clinician sign-in.

ALTER TABLE users
  ADD COLUMN failed_logins   int NOT NULL DEFAULT 0,
  ADD COLUMN locked_until    timestamptz,
  ADD COLUMN totp_enabled_at timestamptz,
  ADD COLUMN totp_last_step  bigint NOT NULL DEFAULT 0;   -- stops a TOTP code being used twice

-- The token a session had before its last rotation. If it shows up again,
-- someone copied it: the session is ended.
ALTER TABLE sessions
  ADD COLUMN previous_token_hash text UNIQUE,
  ADD COLUMN rotated_at          timestamptz;

-- Step two of a clinician sign-in: password passed, waiting for TOTP or SMS code.
CREATE TABLE auth_challenges (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id      uuid NOT NULL REFERENCES users ON DELETE CASCADE,
  method       text NOT NULL CHECK (method IN ('totp', 'sms')),
  code_hash    text,                                -- SMS method only
  attempts     int  NOT NULL DEFAULT 0,
  expires_at   timestamptz NOT NULL,
  consumed_at  timestamptz,
  created_at   timestamptz NOT NULL DEFAULT now(),
  CHECK ((method = 'sms') = (code_hash IS NOT NULL))
);
CREATE INDEX auth_challenges_user ON auth_challenges (user_id, created_at DESC);
