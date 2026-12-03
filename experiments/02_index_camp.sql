-- The indexes the "just add indexes" camp would add to the CLINICAL tables.
-- Throwaway copy only: the brief forbids touching the clinical database, and
-- every index below is extra work on every bedside insert (01_insert_cost.sql).
-- Always run through experiments/run.sh, which prepends the _idx guard.
\timing on
CREATE INDEX enc_patient_adm_idx   ON clinical.encounters (patient_id, admission_date);   -- Q1 self-join
CREATE INDEX enc_type_disch_idx    ON clinical.encounters (visit_type, discharge_date);   -- Q1 filter
CREATE INDEX enc_adm_idx           ON clinical.encounters (admission_date);               -- Q3/Q4 by month
CREATE INDEX enc_spec_adm_idx      ON clinical.encounters (specialty_id, admission_date); -- Q3 by specialty
CREATE INDEX dx_encounter_idx      ON clinical.diagnoses  (encounter_id);                 -- Q2 join
CREATE INDEX dx_code_idx           ON clinical.diagnoses  (icd10_code);                   -- Q2 group
CREATE INDEX px_encounter_idx      ON clinical.procedures (encounter_id);                 -- Q2 join
CREATE INDEX px_code_idx           ON clinical.procedures (cpt_code);                     -- Q2 group
CREATE INDEX bill_encounter_idx    ON clinical.billing    (encounter_id);                 -- Q4 join
VACUUM ANALYZE;
SELECT relname AS index_name, pg_size_pretty(pg_relation_size(oid)) AS size
FROM pg_class WHERE relkind = 'i' AND relname LIKE '%\_idx' ORDER BY relname;
SELECT pg_size_pretty(sum(pg_relation_size(oid))) AS total_index_size
FROM pg_class WHERE relkind = 'i' AND relname LIKE '%\_idx';
