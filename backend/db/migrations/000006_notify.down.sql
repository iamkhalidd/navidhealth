DROP INDEX IF EXISTS conversations_doctor;
DROP INDEX IF EXISTS device_tokens_user;
ALTER TABLE device_tokens DROP CONSTRAINT IF EXISTS device_tokens_platform, DROP COLUMN IF EXISTS last_seen_at;
DROP TABLE IF EXISTS notification_deliveries;
DROP INDEX IF EXISTS notifications_unread;
DROP INDEX IF EXISTS notifications_dedupe;
ALTER TABLE notifications DROP COLUMN IF EXISTS data, DROP COLUMN IF EXISTS dedupe_key;
