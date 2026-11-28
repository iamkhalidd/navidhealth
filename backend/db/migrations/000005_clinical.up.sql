-- Prescribing: structured dose fields, faster expiry, and a starter drug list.
--
-- The drug list is a STARTER CATALOGUE for development. A pharmacist must
-- review every row (strengths, daily maximums, groups, interactions) before
-- launch. Daily maximums are adult values.

ALTER TABLE prescription_items
  ADD COLUMN dose_mg        int CHECK (dose_mg > 0),
  ADD COLUMN times_per_day  int CHECK (times_per_day BETWEEN 1 AND 6),
  ADD COLUMN instructions   text,
  ADD COLUMN position       smallint NOT NULL DEFAULT 0;  -- order as written

CREATE INDEX prescriptions_expiry ON prescriptions (valid_until) WHERE status = 'valid';
CREATE INDEX prescriptions_consult ON prescriptions (consult_id);
CREATE INDEX escalations_consult ON escalations (consult_id);
CREATE INDEX drugs_name ON drugs (lower(name) text_pattern_ops);

INSERT INTO drugs (name, kind, doses_mg, max_daily_mg, how_to_take, allergy_group, controlled) VALUES
  ('Paracetamol',            'tablet',  '{500,1000}',      4000, 'With or without food', NULL, false),
  ('Ibuprofen',              'tablet',  '{200,400}',       2400, 'With food', 'nsaid', false),
  ('Diclofenac',             'tablet',  '{25,50}',          150, 'With food', 'nsaid', false),
  ('Aspirin',                'tablet',  '{75,300}',        4000, 'With food', 'nsaid', false),
  ('Amoxicillin',            'capsule', '{250,500}',       3000, 'With or without food', 'penicillin', false),
  ('Flucloxacillin',         'capsule', '{250,500}',       4000, 'One hour before food', 'penicillin', false),
  ('Azithromycin',           'tablet',  '{250,500}',        500, 'Once a day', 'macrolide', false),
  ('Erythromycin',           'tablet',  '{250,500}',       4000, 'Before food', 'macrolide', false),
  ('Ciprofloxacin',          'tablet',  '{250,500,750}',   1500, 'Not with milk or antacids', 'fluoroquinolone', false),
  ('Metronidazole',          'tablet',  '{200,400,500}',   2000, 'With food. No alcohol', 'nitroimidazole', false),
  ('Co-trimoxazole',         'tablet',  '{480,960}',       1920, 'Drink plenty of water', 'sulfonamide', false),
  ('Artemether-lumefantrine','tablet',  '{20,40,60,80}',    160, 'With fatty food or milk. Dose is artemether mg', NULL, false),
  ('Omeprazole',             'capsule', '{20,40}',           80, 'Before breakfast', NULL, false),
  ('Amlodipine',             'tablet',  '{5,10}',            10, 'Once a day', NULL, false),
  ('Lisinopril',             'tablet',  '{5,10,20}',         80, 'Once a day', 'ace_inhibitor', false),
  ('Metformin',              'tablet',  '{500,850,1000}',  3000, 'With meals', NULL, false),
  ('Loratadine',             'tablet',  '{10}',              10, 'Once a day', NULL, false),
  ('Cetirizine',             'tablet',  '{10}',              10, 'Once a day', NULL, false),
  ('Warfarin',               'tablet',  '{1,3,5}',           15, 'Same time each day', NULL, false),
  ('Tramadol',               'capsule', '{50,100}',         400, 'May cause drowsiness', 'opioid', true);

INSERT INTO drug_interactions (drug_a, drug_b, severity, note)
SELECT least(a.id, b.id), greatest(a.id, b.id), x.severity, x.note
FROM (VALUES
  ('Ibuprofen', 'Diclofenac', 'stop', 'Two NSAIDs together: choose one.'),
  ('Ibuprofen', 'Aspirin',    'warn', 'Two NSAIDs: more stomach bleeding; ibuprofen can block aspirin''s heart protection.'),
  ('Diclofenac', 'Aspirin',   'warn', 'Two NSAIDs: more stomach bleeding.'),
  ('Warfarin', 'Aspirin',     'warn', 'Higher bleeding risk.'),
  ('Warfarin', 'Ibuprofen',   'warn', 'Higher bleeding risk.'),
  ('Warfarin', 'Diclofenac',  'warn', 'Higher bleeding risk.'),
  ('Warfarin', 'Metronidazole', 'warn', 'Raises INR: bleeding risk. Check INR.'),
  ('Warfarin', 'Ciprofloxacin', 'warn', 'Raises INR: bleeding risk. Check INR.'),
  ('Warfarin', 'Co-trimoxazole', 'warn', 'Raises INR: bleeding risk. Check INR.'),
  ('Warfarin', 'Erythromycin', 'warn', 'Raises INR: bleeding risk. Check INR.'),
  ('Ibuprofen', 'Lisinopril', 'warn', 'Can harm the kidneys and weaken blood-pressure control.'),
  ('Diclofenac', 'Lisinopril', 'warn', 'Can harm the kidneys and weaken blood-pressure control.'),
  ('Azithromycin', 'Ciprofloxacin', 'warn', 'Both can lengthen the QT interval.'),
  ('Erythromycin', 'Amlodipine', 'warn', 'Raises amlodipine levels: watch for low blood pressure.')
) AS x(a_name, b_name, severity, note)
JOIN drugs a ON a.name = x.a_name
JOIN drugs b ON b.name = x.b_name;
