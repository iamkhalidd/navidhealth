DELETE FROM drug_interactions;
DELETE FROM drugs WHERE NOT EXISTS (SELECT 1 FROM prescription_items i WHERE i.drug_id = drugs.id);
DROP INDEX IF EXISTS drugs_name;
DROP INDEX IF EXISTS escalations_consult;
DROP INDEX IF EXISTS prescriptions_consult;
DROP INDEX IF EXISTS prescriptions_expiry;
ALTER TABLE prescription_items DROP COLUMN position, DROP COLUMN instructions, DROP COLUMN times_per_day, DROP COLUMN dose_mg;
