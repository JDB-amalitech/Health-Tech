-- The bedside cost of indexes: time new rows arriving in the clinical tables.
-- Run BEFORE and AFTER 02_index_camp.sql. Everything is rolled back.
-- Always run through experiments/run.sh, which prepends the _idx guard.
--   (a) 100,000 encounters + 100,000 diagnoses + 100,000 bills in bulk
--   (b) 5,000 single-row encounter inserts, one statement each (like an EHR)
\timing on
BEGIN;
INSERT INTO clinical.encounters
SELECT encounter_id + 1000000000, patient_id, provider_id, department_id, visit_type, admission_date,
       discharge_date, admission_source, discharge_disposition, specialty_id
FROM clinical.encounters LIMIT 100000;
INSERT INTO clinical.diagnoses
SELECT diagnosis_id + 1000000000, encounter_id, icd10_code, icd10_description, is_primary, diagnosed_at
FROM clinical.diagnoses LIMIT 100000;
INSERT INTO clinical.billing
SELECT billing_id + 1000000000, encounter_id, charge_amount, payer_type, billed_at, paid_amount, payment_status
FROM clinical.billing LIMIT 100000;
DO $$
BEGIN
    FOR i IN 1..5000 LOOP
        INSERT INTO clinical.encounters
        VALUES (1500000000 + i, 700001 + i, 3001, 201, 'inpatient', DATE '2026-09-01',
                NULL, 'walk_in', NULL, 101);
    END LOOP;
END $$;
ROLLBACK;
