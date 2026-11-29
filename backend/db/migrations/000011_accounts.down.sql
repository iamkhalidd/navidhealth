-- The 'account' access_area value stays: Postgres can't drop enum values.
ALTER TABLE users
  DROP COLUMN IF EXISTS suspended_at,
  DROP COLUMN IF EXISTS suspended_reason;
