-- Admin: platform settings and announcements.

-- One row. Bookings can be paused (with a message patients see), and the
-- fee a doctor may set is kept inside a range.
CREATE TABLE platform_settings (
  id               boolean     PRIMARY KEY DEFAULT true CHECK (id),
  bookings_paused  boolean     NOT NULL DEFAULT false,
  pause_message    text,
  fee_min_kobo     bigint      NOT NULL DEFAULT 0 CHECK (fee_min_kobo >= 0),
  fee_max_kobo     bigint      NOT NULL DEFAULT 10000000 CHECK (fee_max_kobo <= 10000000),
  updated_by       uuid        REFERENCES users(id),
  updated_at       timestamptz NOT NULL DEFAULT now(),
  CHECK (fee_min_kobo <= fee_max_kobo)
);
INSERT INTO platform_settings DEFAULT VALUES;

-- A message sent to every patient, every doctor, or both, as an in-app
-- notification and a push.
CREATE TABLE announcements (
  id          uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  audience    text        NOT NULL CHECK (audience IN ('patients', 'doctors', 'everyone')),
  title       text        NOT NULL,
  body        text        NOT NULL,
  sent_by     uuid        NOT NULL REFERENCES users(id),
  reached     int         NOT NULL DEFAULT 0,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX announcements_recent ON announcements (created_at DESC);

ALTER TYPE access_area ADD VALUE IF NOT EXISTS 'settings';
ALTER TYPE access_area ADD VALUE IF NOT EXISTS 'announcement';
