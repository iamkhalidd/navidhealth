-- Privacy: data exports as a job, and closing deleted accounts.

-- A closed account keeps its user row (the access log points at it) but loses
-- its phone and email, so the phone can sign up again as a new person.
ALTER TABLE users DROP CONSTRAINT users_check;
ALTER TABLE users ADD CONSTRAINT users_contact
  CHECK (status = 'deleted' OR phone IS NOT NULL OR email IS NOT NULL);
CREATE INDEX users_deletion ON users (deletion_requested_at) WHERE status = 'deletion_pending';

-- Set when the account behind a patient is closed. The clinical record is kept
-- for as long as the law requires; the person can no longer be reached or sign in.
ALTER TABLE patients ADD COLUMN closed_at timestamptz;

ALTER TABLE data_exports
  ADD COLUMN patient_id  uuid REFERENCES patients,
  ADD COLUMN attempts    int NOT NULL DEFAULT 0,
  ADD COLUMN error       text,
  ADD COLUMN started_at  timestamptz,
  ADD COLUMN ready_at    timestamptz,
  ADD COLUMN downloads   int NOT NULL DEFAULT 0;
CREATE INDEX data_exports_queue ON data_exports (created_at) WHERE status IN ('queued', 'running');
CREATE INDEX data_exports_user ON data_exports (user_id, created_at DESC);
CREATE INDEX data_exports_expiry ON data_exports (expires_at) WHERE status = 'ready';
