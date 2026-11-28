DROP INDEX IF EXISTS doctors_applicants;
ALTER TABLE partners DROP COLUMN IF EXISTS paused_reason;
DROP INDEX IF EXISTS refunds_waiting;
ALTER TABLE refunds DROP CONSTRAINT IF EXISTS refunds_reject_reason,
  DROP COLUMN IF EXISTS reject_reason,
  DROP COLUMN IF EXISTS ticket_id;
DROP INDEX IF EXISTS support_tickets_queue;
ALTER TABLE support_tickets DROP COLUMN IF EXISTS number;
ALTER TABLE users DROP COLUMN IF EXISTS display_name;
