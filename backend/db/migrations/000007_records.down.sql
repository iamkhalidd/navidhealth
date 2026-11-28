DELETE FROM lab_tests WHERE name IN ('Full blood count', 'Malaria parasite (MP)', 'Widal test', 'Fasting blood sugar',
  'HbA1c', 'Lipid profile', 'Kidney function (E/U/Cr)', 'Liver function', 'Urinalysis', 'Pregnancy test (urine)',
  'Hepatitis B surface antigen', 'HIV screening', 'ECG')
  AND id NOT IN (SELECT test_id FROM lab_order_tests);  -- keep tests that orders point at
DROP INDEX IF EXISTS medication_doses_patient;
DROP INDEX IF EXISTS reminders_patient;
DROP INDEX IF EXISTS lab_orders_patient;
DROP INDEX IF EXISTS lab_orders_doctor;
DROP INDEX IF EXISTS lab_results_order;
ALTER TABLE lab_results DROP COLUMN entered_by, DROP COLUMN critical, DROP COLUMN doctor_comment;
DROP INDEX IF EXISTS patient_guardians_guardian;
DROP TABLE family_invites;
