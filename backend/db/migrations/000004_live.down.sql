ALTER TABLE consults
  DROP COLUMN IF EXISTS recording_decided_at,
  DROP COLUMN IF EXISTS recording_asked_at,
  DROP COLUMN IF EXISTS waiting_since;
