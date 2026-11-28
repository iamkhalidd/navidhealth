-- Navid: first schema. PostgreSQL 16+.
-- Conventions:
--   * ids are UUIDs (gen_random_uuid), except the append-only access log.
--   * money is in kobo (bigint). ₦8,000 = 800000.
--   * every time is timestamptz (stored UTC, shown in WAT by the apps).
--   * soft delete only where the product needs an undo (accounts).

CREATE EXTENSION IF NOT EXISTS btree_gist;  -- no double-booked doctors
CREATE EXTENSION IF NOT EXISTS citext;      -- case-insensitive emails

-- ---------------------------------------------------------------------------
-- Shared helpers
-- ---------------------------------------------------------------------------

CREATE FUNCTION set_updated_at() RETURNS trigger AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END $$ LANGUAGE plpgsql;

-- ---------------------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------------------

CREATE TYPE user_role        AS ENUM ('patient', 'doctor', 'pharmacist', 'lab', 'admin');
CREATE TYPE user_status      AS ENUM ('active', 'pending', 'suspended', 'deletion_pending', 'deleted');
CREATE TYPE otp_purpose      AS ENUM ('sign_in', 'delete_account', 'doctor_2fa');
CREATE TYPE consult_mode     AS ENUM ('video', 'audio', 'chat');
CREATE TYPE consult_status   AS ENUM ('held', 'booked', 'waiting', 'in_progress', 'note_to_sign',
                                      'completed', 'cancelled', 'no_show', 'expired');
CREATE TYPE doctor_status    AS ENUM ('applied', 'more_info', 'approved', 'rejected', 'suspended');
CREATE TYPE pay_method       AS ENUM ('card', 'ussd', 'transfer', 'hmo');
CREATE TYPE pay_status       AS ENUM ('pending', 'paid', 'failed', 'refunded', 'partly_refunded');
CREATE TYPE refund_status    AS ENUM ('requested', 'awaiting_second_approval', 'approved', 'paid', 'rejected');
CREATE TYPE rx_status        AS ENUM ('valid', 'used', 'expired', 'cancelled');
CREATE TYPE partner_type     AS ENUM ('pharmacy', 'lab');
CREATE TYPE partner_status   AS ENUM ('pending', 'active', 'paused');
CREATE TYPE request_kind     AS ENUM ('refill', 'lab_result', 'sick_note');
CREATE TYPE request_status   AS ENUM ('open', 'done', 'declined');
CREATE TYPE urgency          AS ENUM ('now', 'same_day', 'referral');
CREATE TYPE access_action    AS ENUM ('view', 'change', 'emergency', 'export', 'decision');
CREATE TYPE access_area      AS ENUM ('chart', 'application', 'support', 'partner', 'audit_log', 'payment');
CREATE TYPE ticket_kind      AS ENUM ('refund', 'complaint', 'clinical_complaint', 'tech');
CREATE TYPE ticket_status    AS ENUM ('open', 'waiting', 'escalated', 'resolved');
CREATE TYPE export_format    AS ENUM ('pdf', 'fhir');
CREATE TYPE job_status       AS ENUM ('queued', 'running', 'ready', 'failed', 'expired');
CREATE TYPE notify_channel   AS ENUM ('push', 'sms', 'whatsapp');

-- ---------------------------------------------------------------------------
-- Accounts and sign-in
-- ---------------------------------------------------------------------------

CREATE TABLE users (
  id                     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  role                   user_role   NOT NULL,
  status                 user_status NOT NULL DEFAULT 'active',
  phone                  text UNIQUE,                 -- E.164, e.g. +2348035550142
  email                  citext UNIQUE,
  password_hash          text,                        -- argon2id; doctors, staff, admins
  totp_secret_enc        bytea,                       -- encrypted with the app key
  language               text NOT NULL DEFAULT 'en',  -- en, pcm, yo, ha, ig
  deletion_requested_at  timestamptz,                 -- 30-day undo window starts here
  created_at             timestamptz NOT NULL DEFAULT now(),
  updated_at             timestamptz NOT NULL DEFAULT now(),
  CHECK (phone IS NOT NULL OR email IS NOT NULL),
  CHECK (role = 'patient' OR password_hash IS NOT NULL)
);
CREATE TRIGGER users_updated BEFORE UPDATE ON users FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- One-time SMS codes. Only the hash is kept.
CREATE TABLE otp_codes (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  phone        text        NOT NULL,
  purpose      otp_purpose NOT NULL,
  code_hash    text        NOT NULL,
  attempts     int         NOT NULL DEFAULT 0,
  expires_at   timestamptz NOT NULL,
  consumed_at  timestamptz,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX otp_codes_phone ON otp_codes (phone, purpose, created_at DESC);

-- Refresh tokens. Access tokens are short-lived JWTs and are not stored.
CREATE TABLE sessions (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id             uuid NOT NULL REFERENCES users ON DELETE CASCADE,
  refresh_token_hash  text NOT NULL UNIQUE,
  device_name         text,
  platform            text,                           -- android, ios, web
  ip                  inet,
  last_used_at        timestamptz NOT NULL DEFAULT now(),
  expires_at          timestamptz NOT NULL,
  revoked_at          timestamptz,
  created_at          timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX sessions_user ON sessions (user_id) WHERE revoked_at IS NULL;

CREATE TABLE device_tokens (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users ON DELETE CASCADE,
  fcm_token   text NOT NULL UNIQUE,
  platform    text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------------
-- Patients and family
-- ---------------------------------------------------------------------------

-- A patient is a person who gets care. Children may have no login (user_id NULL).
CREATE TABLE patients (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id        uuid UNIQUE REFERENCES users ON DELETE SET NULL,
  navid_id       text NOT NULL UNIQUE,               -- shown on charts, e.g. NV-48213
  full_name      text NOT NULL,
  date_of_birth  date,
  sex            text CHECK (sex IN ('female', 'male', 'other')),
  blood_group    text,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER patients_updated BEFORE UPDATE ON patients FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- Who may book for whom. Under-18s need a guardian; adults agree (e.g. by SMS).
CREATE TABLE patient_guardians (
  patient_id       uuid NOT NULL REFERENCES patients ON DELETE CASCADE,
  guardian_id      uuid NOT NULL REFERENCES patients ON DELETE CASCADE,
  relation         text NOT NULL,                    -- Child, Parent, Spouse...
  consent_method   text NOT NULL,                    -- guardian, sms
  consented_at     timestamptz NOT NULL DEFAULT now(),
  revoked_at       timestamptz,
  PRIMARY KEY (patient_id, guardian_id),
  CHECK (patient_id <> guardian_id)
);

CREATE TABLE allergies (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id   uuid NOT NULL REFERENCES patients ON DELETE CASCADE,
  substance    text NOT NULL,
  drug_group   text,                                 -- matched against drugs.allergy_group
  reaction     text,
  recorded_by  uuid REFERENCES users,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX allergies_patient ON allergies (patient_id);

CREATE TABLE conditions (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id   uuid NOT NULL REFERENCES patients ON DELETE CASCADE,
  name         text NOT NULL,
  icd10        text,
  since        date,
  recorded_by  uuid REFERENCES users,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX conditions_patient ON conditions (patient_id);

CREATE TABLE vitals (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id   uuid NOT NULL REFERENCES patients ON DELETE CASCADE,
  kind         text NOT NULL,                        -- bp, pulse, weight, glucose, temp
  value        numeric NOT NULL,
  value2       numeric,                              -- diastolic for bp
  unit         text NOT NULL,
  source       text NOT NULL DEFAULT 'patient',      -- patient, doctor, device
  measured_at  timestamptz NOT NULL,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX vitals_patient ON vitals (patient_id, kind, measured_at DESC);

CREATE TABLE hmo_memberships (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id   uuid NOT NULL REFERENCES patients ON DELETE CASCADE,
  provider     text NOT NULL,
  member_id    text NOT NULL,
  plan         text,
  verified_at  timestamptz,
  created_at   timestamptz NOT NULL DEFAULT now(),
  UNIQUE (provider, member_id)
);

-- Consent to telemedicine and data use. A new row per version accepted.
CREATE TABLE consents (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id       uuid NOT NULL REFERENCES patients ON DELETE CASCADE,
  given_by         uuid NOT NULL REFERENCES users,   -- the guardian, for a child
  version          text NOT NULL,
  record_consults  boolean NOT NULL,
  ai_notes         boolean NOT NULL,
  share_with_gp    boolean NOT NULL,
  help_research    boolean NOT NULL DEFAULT false,
  accepted_at      timestamptz NOT NULL DEFAULT now(),
  ip               inet
);
CREATE INDEX consents_patient ON consents (patient_id, accepted_at DESC);

-- ---------------------------------------------------------------------------
-- Doctors
-- ---------------------------------------------------------------------------

CREATE TABLE doctors (
  user_id        uuid PRIMARY KEY REFERENCES users ON DELETE CASCADE,
  folio_number   text NOT NULL UNIQUE,               -- MDCN folio
  full_name      text NOT NULL,
  title          text NOT NULL DEFAULT 'Dr.',
  specialty      text NOT NULL,
  years          int  NOT NULL DEFAULT 0,
  credentials    text,
  bio            text,
  languages      text[] NOT NULL DEFAULT '{en}',
  modes          consult_mode[] NOT NULL DEFAULT '{video,audio,chat}',
  fee_kobo       bigint NOT NULL CHECK (fee_kobo >= 0),
  status         doctor_status NOT NULL DEFAULT 'applied',
  approved_at    timestamptz,
  rating_sum     int NOT NULL DEFAULT 0,
  rating_count   int NOT NULL DEFAULT 0,
  online         boolean NOT NULL DEFAULT false,      -- "available now"
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER doctors_updated BEFORE UPDATE ON doctors FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE INDEX doctors_find ON doctors (specialty) WHERE status = 'approved';

-- Admin review of an application. Approve needs every check to pass; the
-- first month needs two approvals, so each approval is its own row.
CREATE TABLE doctor_reviews (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  doctor_id    uuid NOT NULL REFERENCES doctors ON DELETE CASCADE,
  admin_id     uuid NOT NULL REFERENCES users,
  decision     text NOT NULL CHECK (decision IN ('approved', 'asked_more', 'rejected')),
  checks       jsonb NOT NULL,                       -- {"licence":true,"id":true,...}
  reason       text,
  created_at   timestamptz NOT NULL DEFAULT now(),
  CHECK (decision = 'approved' OR reason IS NOT NULL)
);

-- Weekly hours. Changes apply to new bookings only (bookings keep their time).
CREATE TABLE availability_rules (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  doctor_id   uuid NOT NULL REFERENCES doctors ON DELETE CASCADE,
  weekday     smallint NOT NULL CHECK (weekday BETWEEN 1 AND 7),  -- ISO, Monday = 1
  starts      time NOT NULL,
  ends        time NOT NULL,
  slot_mins   smallint NOT NULL DEFAULT 20,
  CHECK (ends > starts)
);
CREATE INDEX availability_doctor ON availability_rules (doctor_id, weekday);

-- Time blocked on the schedule (drag to block).
CREATE TABLE time_blocks (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  doctor_id   uuid NOT NULL REFERENCES doctors ON DELETE CASCADE,
  during      tstzrange NOT NULL,
  reason      text,
  created_at  timestamptz NOT NULL DEFAULT now(),
  EXCLUDE USING gist (doctor_id WITH =, during WITH &&)
);

-- ---------------------------------------------------------------------------
-- Consults, booking and payment
-- ---------------------------------------------------------------------------

CREATE TABLE consults (
  id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id         uuid NOT NULL REFERENCES patients,
  doctor_id          uuid NOT NULL REFERENCES doctors,
  booked_by          uuid NOT NULL REFERENCES users,
  mode               consult_mode   NOT NULL,
  status             consult_status NOT NULL DEFAULT 'held',
  during             tstzrange NOT NULL,             -- the slot
  hold_expires_at    timestamptz,                    -- slot held 5 min after tap
  reason             text NOT NULL,
  triage_answers     jsonb NOT NULL DEFAULT '{}',
  red_flag           boolean NOT NULL DEFAULT false,
  price_kobo         bigint NOT NULL CHECK (price_kobo >= 0),
  consent_id         uuid REFERENCES consents,
  rescheduled_from   uuid REFERENCES consults,
  video_room         text UNIQUE,                    -- LiveKit room name
  recording_allowed  boolean NOT NULL DEFAULT false,
  started_at         timestamptz,
  ended_at           timestamptz,
  cancelled_at       timestamptz,
  cancel_reason      text,
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now(),
  -- A doctor can't have two live bookings that overlap.
  EXCLUDE USING gist (doctor_id WITH =, during WITH &&)
    WHERE (status IN ('held', 'booked', 'waiting', 'in_progress'))
);
CREATE TRIGGER consults_updated BEFORE UPDATE ON consults FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE INDEX consults_patient ON consults (patient_id, lower(during) DESC);
CREATE INDEX consults_doctor_day ON consults (doctor_id, lower(during));
CREATE INDEX consults_holds ON consults (hold_expires_at) WHERE status = 'held';

CREATE TABLE payments (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  consult_id     uuid NOT NULL REFERENCES consults,
  payer_id       uuid NOT NULL REFERENCES users,
  method         pay_method NOT NULL,
  status         pay_status NOT NULL DEFAULT 'pending',
  amount_kobo    bigint NOT NULL CHECK (amount_kobo >= 0),   -- includes fees
  fee_kobo       bigint NOT NULL DEFAULT 0,
  reference      text NOT NULL UNIQUE,              -- ours, shown on the receipt
  provider       text NOT NULL,                     -- paystack, hmo
  provider_ref   text UNIQUE,                       -- never card numbers
  hmo_id         uuid REFERENCES hmo_memberships,
  paid_at        timestamptz,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER payments_updated BEFORE UPDATE ON payments FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE INDEX payments_consult ON payments (consult_id);

-- Raw provider webhooks, kept for replay and disputes. Idempotent on event id.
CREATE TABLE payment_events (
  id           bigserial PRIMARY KEY,
  provider     text NOT NULL,
  event_id     text NOT NULL,
  payload      jsonb NOT NULL,
  received_at  timestamptz NOT NULL DEFAULT now(),
  processed_at timestamptz,
  UNIQUE (provider, event_id)
);

-- Refunds over ₦20,000 (2,000,000 kobo) need a second admin.
CREATE TABLE refunds (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  payment_id      uuid NOT NULL REFERENCES payments,
  amount_kobo     bigint NOT NULL CHECK (amount_kobo > 0),
  reason          text NOT NULL,
  status          refund_status NOT NULL DEFAULT 'requested',
  requested_by    uuid NOT NULL REFERENCES users,
  approved_by     uuid REFERENCES users,
  second_approver uuid REFERENCES users,
  provider_ref    text,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  CHECK (second_approver IS NULL OR second_approver <> approved_by),
  CHECK (status NOT IN ('approved', 'paid') OR amount_kobo <= 2000000 OR second_approver IS NOT NULL)
);
CREATE TRIGGER refunds_updated BEFORE UPDATE ON refunds FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE ratings (
  consult_id  uuid PRIMARY KEY REFERENCES consults,
  stars       smallint NOT NULL CHECK (stars BETWEEN 1 AND 5),
  comment     text,
  created_at  timestamptz NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------------
-- Clinical records
-- ---------------------------------------------------------------------------

CREATE TABLE files (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id   uuid REFERENCES patients ON DELETE CASCADE,
  uploaded_by  uuid NOT NULL REFERENCES users,
  kind         text NOT NULL,                       -- lab_pdf, notes_pdf, receipt, photo, export
  storage_key  text NOT NULL UNIQUE,                -- object key in the bucket
  mime         text NOT NULL,
  size_bytes   bigint NOT NULL,
  sha256       text NOT NULL,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX files_patient ON files (patient_id, created_at DESC);

-- One note per consult. The AI draft is kept apart and never signs itself.
CREATE TABLE consult_notes (
  consult_id     uuid PRIMARY KEY REFERENCES consults,
  subjective     text NOT NULL DEFAULT '',
  objective      text NOT NULL DEFAULT '',
  assessment     text NOT NULL DEFAULT '',
  plan           text NOT NULL DEFAULT '',
  icd10_codes    text[] NOT NULL DEFAULT '{}',
  advice         text[] NOT NULL DEFAULT '{}',
  follow_up      text,
  warning_signs  text,
  ai_draft       jsonb,                              -- as generated, for comparison
  ai_used        boolean NOT NULL DEFAULT false,
  signed_by      uuid REFERENCES users,
  signed_at      timestamptz,
  updated_at     timestamptz NOT NULL DEFAULT now(),
  CHECK ((signed_by IS NULL) = (signed_at IS NULL))
);
CREATE TRIGGER notes_updated BEFORE UPDATE ON consult_notes FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- Track edits: one row per save.
CREATE TABLE consult_note_edits (
  id          bigserial PRIMARY KEY,
  consult_id  uuid NOT NULL REFERENCES consult_notes,
  edited_by   uuid NOT NULL REFERENCES users,
  field       text NOT NULL,
  before      text,
  after       text,
  at          timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE drugs (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name           text NOT NULL UNIQUE,
  kind           text NOT NULL,                     -- tablet, syrup, injection
  doses_mg       int[] NOT NULL,
  max_daily_mg   int NOT NULL,
  how_to_take    text,
  allergy_group  text,
  controlled     boolean NOT NULL DEFAULT false
);

-- Pairs of drugs that interact (kept in one order: a < b).
CREATE TABLE drug_interactions (
  drug_a    uuid NOT NULL REFERENCES drugs,
  drug_b    uuid NOT NULL REFERENCES drugs,
  severity  text NOT NULL CHECK (severity IN ('stop', 'warn')),
  note      text NOT NULL,
  PRIMARY KEY (drug_a, drug_b),
  CHECK (drug_a < drug_b)
);

CREATE TABLE partners (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  type         partner_type   NOT NULL,
  name         text NOT NULL,
  area         text NOT NULL,
  address      text,
  phone        text,
  status       partner_status NOT NULL DEFAULT 'pending',
  -- licence, superintendent, payout, test_scan: all four before Active.
  received     text[] NOT NULL DEFAULT '{}',
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  CHECK (status <> 'active' OR received @> '{licence,superintendent,payout,test_scan}')
);
CREATE TRIGGER partners_updated BEFORE UPDATE ON partners FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- Pharmacists and lab staff belong to a partner.
CREATE TABLE partner_staff (
  partner_id  uuid NOT NULL REFERENCES partners ON DELETE CASCADE,
  user_id     uuid NOT NULL REFERENCES users ON DELETE CASCADE,
  PRIMARY KEY (partner_id, user_id)
);

CREATE TABLE prescriptions (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  consult_id   uuid REFERENCES consults,           -- NULL for a refill from the inbox
  patient_id   uuid NOT NULL REFERENCES patients,
  doctor_id    uuid NOT NULL REFERENCES doctors,
  code         text NOT NULL UNIQUE,               -- what the pharmacist checks
  status       rx_status NOT NULL DEFAULT 'valid',
  signed_at    timestamptz NOT NULL DEFAULT now(),
  valid_until  timestamptz NOT NULL,
  used_at      timestamptz,
  used_by      uuid REFERENCES partners,
  CHECK ((status = 'used') = (used_at IS NOT NULL))
);
CREATE INDEX prescriptions_patient ON prescriptions (patient_id, signed_at DESC);

CREATE TABLE prescription_items (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  prescription_id  uuid NOT NULL REFERENCES prescriptions ON DELETE CASCADE,
  drug_id          uuid REFERENCES drugs,
  drug_name        text NOT NULL,                  -- as signed, even if the catalogue changes
  dose             text NOT NULL,
  frequency        text NOT NULL,
  duration_days    int  NOT NULL,
  quantity         text NOT NULL,
  -- Allergy match is a hard stop; going past a warning needs a reason.
  override_reason  text
);

-- Ticks from "Today's medicines".
CREATE TABLE medication_doses (
  patient_id  uuid NOT NULL REFERENCES patients ON DELETE CASCADE,
  item_id     uuid NOT NULL REFERENCES prescription_items ON DELETE CASCADE,
  taken_on    date NOT NULL,
  taken_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (item_id, taken_on)
);

CREATE TABLE lab_tests (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name        text NOT NULL UNIQUE,
  sample      text NOT NULL,                       -- blood, urine, heart
  price_kobo  bigint NOT NULL,
  turnaround  text NOT NULL,
  fasting     boolean NOT NULL DEFAULT false
);

CREATE TABLE lab_orders (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  consult_id  uuid REFERENCES consults,
  patient_id  uuid NOT NULL REFERENCES patients,
  doctor_id   uuid NOT NULL REFERENCES doctors,
  lab_id      uuid NOT NULL REFERENCES partners,
  code        text NOT NULL UNIQUE,
  urgent      boolean NOT NULL DEFAULT false,
  due_by      date,
  created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE lab_order_tests (
  order_id  uuid NOT NULL REFERENCES lab_orders ON DELETE CASCADE,
  test_id   uuid NOT NULL REFERENCES lab_tests,
  PRIMARY KEY (order_id, test_id)
);

-- Results reach the patient only after a doctor signs them.
CREATE TABLE lab_results (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id     uuid NOT NULL REFERENCES lab_orders,
  patient_id   uuid NOT NULL REFERENCES patients,
  file_id      uuid REFERENCES files,
  summary      text,
  abnormal     boolean NOT NULL DEFAULT false,
  received_at  timestamptz NOT NULL DEFAULT now(),
  signed_by    uuid REFERENCES users,
  released_at  timestamptz,
  CHECK (released_at IS NULL OR signed_by IS NOT NULL)
);

CREATE TABLE facilities (
  id       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name     text NOT NULL,
  detail   text,
  phone    text,
  area     text
);

CREATE TABLE escalations (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  consult_id     uuid NOT NULL REFERENCES consults,
  doctor_id      uuid NOT NULL REFERENCES doctors,
  urgency        urgency NOT NULL,
  reasons        text[] NOT NULL,
  note           text NOT NULL DEFAULT '',
  facility_id    uuid REFERENCES facilities,
  send_summary   boolean NOT NULL,
  alert_contact  boolean NOT NULL,
  stay_on_call   boolean NOT NULL,
  created_at     timestamptz NOT NULL DEFAULT now()
);

-- Refill, lab result and sick note requests in the doctor inbox.
CREATE TABLE care_requests (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kind         request_kind NOT NULL,
  patient_id   uuid NOT NULL REFERENCES patients,
  doctor_id    uuid NOT NULL REFERENCES doctors,
  title        text NOT NULL,
  detail       text,
  urgent       boolean NOT NULL DEFAULT false,
  status       request_status NOT NULL DEFAULT 'open',
  ref_id       uuid,                                -- the prescription / result / note it produced
  created_at   timestamptz NOT NULL DEFAULT now(),
  resolved_at  timestamptz
);
CREATE INDEX care_requests_open ON care_requests (doctor_id, urgent DESC, created_at) WHERE status = 'open';

-- ---------------------------------------------------------------------------
-- Messages
-- ---------------------------------------------------------------------------

CREATE TABLE conversations (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id       uuid REFERENCES patients,
  doctor_id        uuid REFERENCES doctors,
  kind             text NOT NULL DEFAULT 'patient' CHECK (kind IN ('patient', 'colleague', 'team')),
  last_message_at  timestamptz,
  created_at       timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX conversations_pair ON conversations (patient_id, doctor_id) WHERE kind = 'patient';

CREATE TABLE conversation_members (
  conversation_id  uuid NOT NULL REFERENCES conversations ON DELETE CASCADE,
  user_id          uuid NOT NULL REFERENCES users ON DELETE CASCADE,
  last_read_at     timestamptz NOT NULL DEFAULT '-infinity',
  PRIMARY KEY (conversation_id, user_id)
);
CREATE INDEX conversation_members_user ON conversation_members (user_id);

CREATE TABLE messages (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  conversation_id  uuid NOT NULL REFERENCES conversations ON DELETE CASCADE,
  sender_id        uuid NOT NULL REFERENCES users,
  client_id        text NOT NULL,                   -- set by the app; makes offline retries safe
  body             text NOT NULL DEFAULT '',
  file_id          uuid REFERENCES files,
  created_at       timestamptz NOT NULL DEFAULT now(),
  UNIQUE (sender_id, client_id),
  CHECK (body <> '' OR file_id IS NOT NULL)
);
CREATE INDEX messages_conversation ON messages (conversation_id, created_at DESC);

-- ---------------------------------------------------------------------------
-- Notifications and reminders
-- ---------------------------------------------------------------------------

CREATE TABLE notifications (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users ON DELETE CASCADE,
  kind        text NOT NULL,                        -- consult_soon, message, rx, lab, payment
  title       text NOT NULL,
  body        text NOT NULL,
  route       text NOT NULL,                        -- where tapping it goes in the app
  read_at     timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX notifications_user ON notifications (user_id, created_at DESC);

-- Per alert kind and channel. Urgent clinical alerts can't be turned off (checked in the API).
CREATE TABLE notification_prefs (
  user_id  uuid NOT NULL REFERENCES users ON DELETE CASCADE,
  kind     text NOT NULL,
  channel  notify_channel NOT NULL,
  enabled  boolean NOT NULL,
  PRIMARY KEY (user_id, kind, channel)
);

CREATE TABLE reminders (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id  uuid NOT NULL REFERENCES patients ON DELETE CASCADE,
  kind        text NOT NULL CHECK (kind IN ('medicine', 'visit', 'test')),
  title       text NOT NULL,
  times       time[] NOT NULL,
  days        smallint[] NOT NULL DEFAULT '{1,2,3,4,5,6,7}',
  item_id     uuid REFERENCES prescription_items ON DELETE SET NULL,
  active      boolean NOT NULL DEFAULT true,
  created_at  timestamptz NOT NULL DEFAULT now()
);

-- Patient app settings that follow the account (privacy, display, data saver).
CREATE TABLE user_settings (
  user_id     uuid PRIMARY KEY REFERENCES users ON DELETE CASCADE,
  settings    jsonb NOT NULL DEFAULT '{}',
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER settings_updated BEFORE UPDATE ON user_settings FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ---------------------------------------------------------------------------
-- Support, exports
-- ---------------------------------------------------------------------------

CREATE TABLE support_tickets (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id      uuid NOT NULL REFERENCES users,
  kind         ticket_kind NOT NULL,
  status       ticket_status NOT NULL DEFAULT 'open',
  subject      text NOT NULL,
  consult_id   uuid REFERENCES consults,
  payment_id   uuid REFERENCES payments,
  assigned_to  uuid REFERENCES users,
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER tickets_updated BEFORE UPDATE ON support_tickets FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE ticket_messages (
  id          bigserial PRIMARY KEY,
  ticket_id   uuid NOT NULL REFERENCES support_tickets ON DELETE CASCADE,
  author_id   uuid NOT NULL REFERENCES users,
  body        text NOT NULL,
  internal    boolean NOT NULL DEFAULT false,
  created_at  timestamptz NOT NULL DEFAULT now()
);

-- Download my data: built by a job, link sent by SMS, expires in 7 days.
CREATE TABLE data_exports (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users ON DELETE CASCADE,
  format      export_format NOT NULL,
  status      job_status NOT NULL DEFAULT 'queued',
  file_id     uuid REFERENCES files,
  expires_at  timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------------
-- Access log: who opened or changed what. Append-only.
-- ---------------------------------------------------------------------------

CREATE TABLE access_log (
  id           bigserial PRIMARY KEY,
  actor_id     uuid NOT NULL REFERENCES users,
  actor_role   user_role NOT NULL,
  patient_id   uuid REFERENCES patients,            -- shown to the patient in Privacy
  area         access_area NOT NULL,
  action       access_action NOT NULL,
  record_type  text NOT NULL,                       -- chart, note, prescription, lab_result...
  record_id    uuid,
  reason       text,                                -- required for emergency access
  ip           inet,
  at           timestamptz NOT NULL DEFAULT now(),
  CHECK (action <> 'emergency' OR reason IS NOT NULL)
);
CREATE INDEX access_log_patient ON access_log (patient_id, at DESC);
CREATE INDEX access_log_actor ON access_log (actor_id, at DESC);

CREATE FUNCTION access_log_readonly() RETURNS trigger AS $$
BEGIN
  RAISE EXCEPTION 'access_log is append-only';
END $$ LANGUAGE plpgsql;

CREATE TRIGGER access_log_no_update BEFORE UPDATE OR DELETE ON access_log
  FOR EACH STATEMENT EXECUTE FUNCTION access_log_readonly();
CREATE TRIGGER access_log_no_truncate BEFORE TRUNCATE ON access_log
  FOR EACH STATEMENT EXECUTE FUNCTION access_log_readonly();
