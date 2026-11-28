-- Health records, labs, reminders, family.

-- Adults must agree by SMS before someone can manage their care.
CREATE TABLE family_invites (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  guardian_id    uuid NOT NULL REFERENCES patients ON DELETE CASCADE,  -- who will help
  invited_by     uuid NOT NULL REFERENCES users,
  phone          text NOT NULL,                                        -- E.164, who must agree
  full_name      text NOT NULL,
  relation       text NOT NULL CHECK (relation IN ('parent', 'spouse', 'other')),
  status         text NOT NULL DEFAULT 'pending'
                 CHECK (status IN ('pending', 'accepted', 'declined', 'cancelled')),
  expires_at     timestamptz NOT NULL,
  decided_at     timestamptz,
  created_at     timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX family_invites_open ON family_invites (guardian_id, phone) WHERE status = 'pending';
CREATE INDEX family_invites_phone ON family_invites (phone) WHERE status = 'pending';
CREATE INDEX patient_guardians_guardian ON patient_guardians (guardian_id) WHERE revoked_at IS NULL;

-- One result per order; the doctor's sign-off note and a critical flag.
ALTER TABLE lab_results
  ADD COLUMN doctor_comment text,
  ADD COLUMN critical       boolean NOT NULL DEFAULT false,
  ADD COLUMN entered_by     uuid REFERENCES users;
CREATE UNIQUE INDEX lab_results_order ON lab_results (order_id);
CREATE INDEX lab_orders_doctor ON lab_orders (doctor_id, created_at DESC);
CREATE INDEX lab_orders_patient ON lab_orders (patient_id, created_at DESC);

CREATE INDEX reminders_patient ON reminders (patient_id);
CREATE INDEX medication_doses_patient ON medication_doses (patient_id, taken_on);

-- STARTER test list for development. Prices and turnaround need sign-off
-- from the lab partners before launch.
INSERT INTO lab_tests (name, sample, price_kobo, turnaround, fasting) VALUES
  ('Full blood count',            'blood',  500000, 'Same day', false),
  ('Malaria parasite (MP)',       'blood',  300000, '2 hours',  false),
  ('Widal test',                  'blood',  300000, 'Same day', false),
  ('Fasting blood sugar',         'blood',  250000, '2 hours',  true),
  ('HbA1c',                       'blood',  900000, '1 day',    false),
  ('Lipid profile',               'blood',  900000, '1 day',    true),
  ('Kidney function (E/U/Cr)',    'blood',  800000, '1 day',    false),
  ('Liver function',              'blood',  800000, '1 day',    false),
  ('Urinalysis',                  'urine',  250000, '2 hours',  false),
  ('Pregnancy test (urine)',      'urine',  200000, '1 hour',   false),
  ('Hepatitis B surface antigen', 'blood',  400000, 'Same day', false),
  ('HIV screening',               'blood',  300000, 'Same day', false),
  ('ECG',                         'heart', 1200000, 'Same day', false)
ON CONFLICT (name) DO NOTHING;
