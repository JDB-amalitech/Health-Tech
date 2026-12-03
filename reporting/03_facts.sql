-- 03_facts.sql - fact and bridge tables (grain: docs/8_decision_notes.md (ADR-1)).
-- Re-run safe: DELETE then INSERT inside one transaction. Readers keep seeing
-- the previous rows until COMMIT (MVCC), so nobody sees a half-loaded table.
-- encounter_key = the kept source encounter_id: stable across rebuilds.
--
-- No FOREIGN KEY constraints on facts and bridges, on purpose: PostgreSQL
-- checks them row by row (one trigger per row per key), which made this step
-- 47 s at 1x and would take tens of minutes at 3x. The same rules are checked
-- set-based after every load by dq/checks/20_reporting_integrity.sql (every
-- key must exist in its dimension; -1 = unknown member), logged in dq_results.

CREATE TABLE IF NOT EXISTS reporting.fact_encounter (
    encounter_key         int PRIMARY KEY,
    patient_key           int  NOT NULL,
    provider_key          int  NOT NULL,   -- version valid on admission
    specialty_key         int  NOT NULL,  -- = discharging specialty
    department_key        int  NOT NULL, -- -1 before 2025-07-01
    visit_type_key        int  NOT NULL,
    admission_date_key    int  NOT NULL,
    discharge_date_key    int  NOT NULL,       -- -1 = open stay
    admission_source      text,
    discharge_disposition text,
    length_of_stay_days   int,
    -- Q4: billing rolled up to this grain. NULL = no bill.
    payer_type            text,
    charge_amount         numeric(12,2),
    paid_amount           numeric(12,2),
    outstanding_amount    numeric(12,2),
    payment_status        text,          -- derived from amounts
    billing_line_count    smallint NOT NULL,
    first_billed_date_key int,
    -- data-quality flags
    dq_dates_invalid      boolean NOT NULL,
    dq_open_stay          boolean NOT NULL,
    dq_orphan_patient     boolean NOT NULL,
    dq_orphan_provider    boolean NOT NULL,
    dq_after_death        boolean NOT NULL
);

-- Indexes INSIDE the reporting layer are fine (they never slow the bedside):
-- one patient's history = a selective lookup by patient_key.
CREATE INDEX IF NOT EXISTS fact_encounter_patient_idx ON reporting.fact_encounter (patient_key);

-- Many-to-many lists: never sum a fact measure across these.
CREATE TABLE IF NOT EXISTS reporting.bridge_encounter_diagnosis (
    encounter_key      int NOT NULL,
    diagnosis_key      int NOT NULL,
    is_primary         boolean NOT NULL,
    diagnosed_date_key int,
    PRIMARY KEY (encounter_key, diagnosis_key)
);

CREATE TABLE IF NOT EXISTS reporting.bridge_encounter_procedure (
    procedure_row_id   int PRIMARY KEY,                       -- source procedure_id
    encounter_key      int NOT NULL,
    procedure_key      int NOT NULL,
    performed_date_key int,
    provider_key       int NOT NULL
);
CREATE INDEX IF NOT EXISTS bridge_proc_encounter_idx ON reporting.bridge_encounter_procedure (encounter_key);

-- Q2 pairs per encounter, pre-computed (ADR-4).
CREATE TABLE IF NOT EXISTS reporting.fact_encounter_dx_px (
    encounter_key      int NOT NULL,
    diagnosis_key      int NOT NULL,
    procedure_key      int NOT NULL,
    admission_date_key int NOT NULL,
    specialty_key      int NOT NULL,
    PRIMARY KEY (encounter_key, diagnosis_key, procedure_key)
);

-- Children first, then the fact.
DELETE FROM reporting.fact_encounter_dx_px;
DELETE FROM reporting.bridge_encounter_procedure;
DELETE FROM reporting.bridge_encounter_diagnosis;
DELETE FROM reporting.fact_encounter;

-- Date -> key, written once.
CREATE OR REPLACE FUNCTION pg_temp.dk(d date) RETURNS int
LANGUAGE sql IMMUTABLE AS $$ SELECT coalesce(to_char(d, 'YYYYMMDD')::int, -1) $$;

INSERT INTO reporting.fact_encounter
SELECT e.encounter_id,
       coalesce(dp.patient_key, -1),
       coalesce(pv.provider_key, -1),
       coalesce(ds.specialty_key, -1),
       coalesce(dd.department_key, -1),
       vt.visit_type_key,
       pg_temp.dk(e.admission_date),
       pg_temp.dk(e.discharge_date),
       e.admission_source,
       e.discharge_disposition,
       e.length_of_stay_days,
       b.payer_type, b.charge_amount, b.paid_amount, b.outstanding_amount, b.payment_status,
       coalesce(b.billing_line_count, 0),
       CASE WHEN b.first_billed_at IS NOT NULL THEN pg_temp.dk(b.first_billed_at) END,
       e.dq_dates_invalid, e.dq_open_stay, e.dq_orphan_patient, e.dq_orphan_provider, e.dq_after_death
FROM staging.encounter e
JOIN      reporting.dim_visit_type vt ON vt.visit_type   = e.visit_type
LEFT JOIN reporting.dim_patient    dp ON dp.patient_id   = e.patient_id
LEFT JOIN reporting.dim_provider   pv ON pv.provider_id  = e.provider_id
                                     AND e.admission_date BETWEEN pv.valid_from AND pv.valid_to
LEFT JOIN reporting.dim_specialty  ds ON ds.specialty_id  = e.specialty_id
LEFT JOIN reporting.dim_department dd ON dd.department_id = e.department_id
LEFT JOIN staging.billing_encounter b ON b.encounter_id   = e.encounter_id;

INSERT INTO reporting.bridge_encounter_diagnosis
SELECT d.encounter_id, dg.diagnosis_key, d.is_primary,
       CASE WHEN d.diagnosed_at IS NOT NULL THEN pg_temp.dk(d.diagnosed_at) END
FROM staging.diagnosis d
JOIN reporting.dim_diagnosis dg ON dg.icd10_code = d.icd10_code;

INSERT INTO reporting.bridge_encounter_procedure
SELECT p.procedure_id, p.encounter_id, pr.procedure_key,
       CASE WHEN p.performed_at IS NOT NULL THEN pg_temp.dk(p.performed_at) END,
       coalesce(pv.provider_key, -1)
FROM staging.procedure p
JOIN reporting.dim_procedure pr ON pr.cpt_code = p.cpt_code
LEFT JOIN reporting.dim_provider pv ON pv.provider_id = p.provider_id
                                   AND p.performed_at BETWEEN pv.valid_from AND pv.valid_to;

INSERT INTO reporting.fact_encounter_dx_px
SELECT DISTINCT f.encounter_key, d.diagnosis_key, p.procedure_key, f.admission_date_key, f.specialty_key
FROM reporting.fact_encounter f
JOIN reporting.bridge_encounter_diagnosis d ON d.encounter_key = f.encounter_key
JOIN reporting.bridge_encounter_procedure p ON p.encounter_key = f.encounter_key;
