-- Step 5: waiting room and the live call.
ALTER TABLE consults
  ADD COLUMN waiting_since      timestamptz,   -- patient entered the waiting room
  ADD COLUMN recording_asked_at timestamptz,   -- doctor asked to record
  ADD COLUMN recording_decided_at timestamptz; -- patient answered
