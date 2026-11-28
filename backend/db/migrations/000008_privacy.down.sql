DROP INDEX IF EXISTS data_exports_expiry;
DROP INDEX IF EXISTS data_exports_user;
DROP INDEX IF EXISTS data_exports_queue;
ALTER TABLE data_exports
  DROP COLUMN IF EXISTS downloads,
  DROP COLUMN IF EXISTS ready_at,
  DROP COLUMN IF EXISTS started_at,
  DROP COLUMN IF EXISTS error,
  DROP COLUMN IF EXISTS attempts,
  DROP COLUMN IF EXISTS patient_id;

ALTER TABLE patients DROP COLUMN IF EXISTS closed_at;

DROP INDEX IF EXISTS users_deletion;
ALTER TABLE users DROP CONSTRAINT IF EXISTS users_contact;
-- Fails if a closed account exists, which is the point: its phone is gone.
ALTER TABLE users ADD CONSTRAINT users_check CHECK (phone IS NOT NULL OR email IS NOT NULL);
