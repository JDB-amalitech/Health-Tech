-- Shared building blocks for the dq checks (person key; readmission base).
-- Provider moves live in staging.provider_move (reporting/01_staging.sql).
-- Files starting with "_" are setup, run first by the DQ runner; they are
-- not checks. Defined once here so the checks don't repeat the logic.
-- Lives in the dq schema (owned by reporting_etl); clinical is only read.

-- "Same person" key: defined ONCE in reporting/01_staging.sql (staging.patient)
-- and reused here, so DQ checks and the reporting model agree. Checks 03, 17, 18.
-- (Run the refresh, or at least 01_staging.sql, before the checks.)
CREATE OR REPLACE VIEW dq.person AS
SELECT patient_id, person_key, person_records::bigint AS records
FROM staging.patient;

-- Every closed inpatient stay: the widest possible denominator, before any
-- exclusion is decided. Each check shows what one exclusion would remove.
CREATE OR REPLACE VIEW dq.index_stay AS
SELECT e.encounter_id,
       e.patient_id,
       e.specialty_id,
       e.department_id,
       e.admission_date,
       e.discharge_date,
       e.discharge_disposition
FROM clinical.encounters e
WHERE e.visit_type = 'inpatient'
  AND e.discharge_date IS NOT NULL;

-- Every later encounter (ANY visit type) of the same patient that starts
-- 0-30 days after an index discharge. Checks filter it as they need.
CREATE OR REPLACE VIEW dq.followup_30d AS
SELECT i.encounter_id                    AS index_encounter_id,
       i.discharge_disposition           AS index_disposition,
       i.specialty_id                    AS index_specialty_id,
       r.encounter_id                    AS followup_encounter_id,
       r.visit_type                      AS followup_visit_type,
       r.specialty_id                    AS followup_specialty_id,
       r.admission_date - i.discharge_date AS gap_days
FROM dq.index_stay i
JOIN clinical.encounters r
  ON r.patient_id      = i.patient_id
 AND r.encounter_id   <> i.encounter_id
 AND r.admission_date >= i.discharge_date
 AND r.admission_date <= i.discharge_date + 30;

-- Replaced by staging.provider_move (reporting/01_staging.sql).
DROP VIEW IF EXISTS dq.provider_move;
