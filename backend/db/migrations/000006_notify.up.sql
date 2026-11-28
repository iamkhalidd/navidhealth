-- Messages, notifications and push.

-- Notifications: a key so the same reminder isn't made twice, and data for the app.
ALTER TABLE notifications
  ADD COLUMN dedupe_key  text,
  ADD COLUMN data        jsonb NOT NULL DEFAULT '{}';
CREATE UNIQUE INDEX notifications_dedupe ON notifications (user_id, dedupe_key) WHERE dedupe_key IS NOT NULL;
CREATE INDEX notifications_unread ON notifications (user_id) WHERE read_at IS NULL;

-- One row per notification and channel (push, sms, whatsapp). A worker sends
-- them after the change commits and retries with backoff.
CREATE TABLE notification_deliveries (
  id               bigserial PRIMARY KEY,
  notification_id  uuid NOT NULL REFERENCES notifications ON DELETE CASCADE,
  channel          notify_channel NOT NULL,
  status           text NOT NULL DEFAULT 'pending'
                   CHECK (status IN ('pending', 'sending', 'sent', 'failed', 'skipped')),
  attempts         int  NOT NULL DEFAULT 0,
  next_at          timestamptz NOT NULL DEFAULT now(),
  last_error       text,
  sent_at          timestamptz,
  UNIQUE (notification_id, channel)
);
CREATE INDEX notification_deliveries_due ON notification_deliveries (next_at) WHERE status IN ('pending', 'sending');

ALTER TABLE device_tokens
  ADD COLUMN last_seen_at timestamptz NOT NULL DEFAULT now(),
  ADD CONSTRAINT device_tokens_platform CHECK (platform IN ('android', 'ios', 'web'));
CREATE INDEX device_tokens_user ON device_tokens (user_id);

CREATE INDEX conversations_doctor ON conversations (doctor_id, last_message_at DESC);
