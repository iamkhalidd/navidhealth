-- Admin: names for staff, ticket numbers, refund decisions, partner pauses.

-- Shown in the audit log and on decisions ("Logged as Funke Adebayo").
ALTER TABLE users ADD COLUMN display_name text;

-- Short number support quotes to people, e.g. #4400.
ALTER TABLE support_tickets
  ADD COLUMN number bigint GENERATED ALWAYS AS IDENTITY (START WITH 4400) UNIQUE;
CREATE INDEX support_tickets_queue ON support_tickets (status, created_at);

-- Why a refund was rejected, and the ticket it came from.
ALTER TABLE refunds
  ADD COLUMN ticket_id     uuid REFERENCES support_tickets,
  ADD COLUMN reject_reason text,
  ADD CONSTRAINT refunds_reject_reason CHECK (status <> 'rejected' OR reject_reason IS NOT NULL);
CREATE INDEX refunds_waiting ON refunds (created_at) WHERE status IN ('requested', 'awaiting_second_approval');

ALTER TABLE partners ADD COLUMN paused_reason text;

CREATE INDEX doctors_applicants ON doctors (created_at) WHERE status IN ('applied', 'more_info');
