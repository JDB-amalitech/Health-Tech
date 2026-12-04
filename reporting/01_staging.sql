-- 01_staging.sql - cleaned, de-duplicated copies of clinical data.
-- Re-run safe: tables are created once, then emptied and reloaded (TRUNCATE +
-- INSERT) inside ONE transaction opened by the runner. If any statement fails,
-- the whole step rolls back and the previous staging data stays.
-- Every rule below comes from a finding in docs/2_data_problems.md (# in brackets).

CREATE TABLE IF NOT EXISTS staging.patient (
    patient_id     int  PRIMARY KEY,
    first_name     text,
    last_name      text,
    date_of_birth  date,
    dob_is_valid   boolean NOT NULL,      -- [#23] not after extract end, not before 1900
    sex            text NOT NULL CHECK (sex IN ('Female', 'Male', 'Unknown')),  -- [#25]
    sex_source     text,                  -- raw value kept for traceability
    city           text,
    region         text,
    registered_at  date,
    person_key     text NOT NULL,         -- [#15] same name + DOB = same person
    person_records int  NOT NULL          -- patient_ids sharing this person_key
);

-- [#12] duplicate encounters: every source id -> the id that is kept (lowest).
CREATE TABLE IF NOT EXISTS staging.encounter_map (
    source_encounter_id int PRIMARY KEY,
    encounter_id        int NOT NULL
);

CREATE TABLE IF NOT EXISTS staging.encounter (
    encounter_id          int  PRIMARY KEY,
    patient_id            int  NOT NULL,
    provider_id           int  NOT NULL,
    department_id         int,            -- [#6] NULL before 2025-07-01, kept NULL
    specialty_id          int,
    visit_type            text NOT NULL,
    admission_date        date NOT NULL,
    discharge_date        date,
    admission_source      text,
    discharge_disposition text,
    length_of_stay_days   int,            -- NULL if open or dates invalid
    dq_dates_invalid      boolean NOT NULL,  -- [#13] discharge before admission
    dq_open_stay          boolean NOT NULL,  -- [#16]
    dq_orphan_patient     boolean NOT NULL,  -- [#21]
    dq_orphan_provider    boolean NOT NULL,  -- [#21]
    dq_after_death        boolean NOT NULL   -- [#1]
);

-- [#2, #8] billing rolled up to the encounter grain (ADR-1).
CREATE TABLE IF NOT EXISTS staging.billing_encounter (
    encounter_id       int PRIMARY KEY,
    payer_type         text,
    charge_amount      numeric(12,2) NOT NULL,
    paid_amount        numeric(12,2) NOT NULL,
    outstanding_amount numeric(12,2) NOT NULL,
    payment_status     text NOT NULL,   -- DERIVED from amounts
    billing_line_count smallint NOT NULL,
    first_billed_at    date
);

-- [#7] bills whose encounter does not exist: kept, reported as "unattributed".
CREATE TABLE IF NOT EXISTS staging.billing_unattributed (
    billing_id     int PRIMARY KEY,
    encounter_id   int,
    charge_amount  numeric(12,2),
    paid_amount    numeric(12,2),
    payer_type     text,
    billed_at      date
);

-- [#10, #14] one row per encounter x normalised ICD-10 code.
CREATE TABLE IF NOT EXISTS staging.diagnosis (
    encounter_id      int  NOT NULL,
    icd10_code        text NOT NULL,
    icd10_description text,
    is_primary        boolean NOT NULL,
    diagnosed_at      date,
    PRIMARY KEY (encounter_id, icd10_code)
);

CREATE TABLE IF NOT EXISTS staging.procedure (
    procedure_id    int  PRIMARY KEY,
    encounter_id    int  NOT NULL,
    cpt_code        text NOT NULL,
    cpt_description text,
    performed_at    date,
    provider_id     int
);

-- Today's snapshot of the provider table: what dim_provider compares against.
CREATE TABLE IF NOT EXISTS staging.provider (
    provider_id   int PRIMARY KEY,
    full_name     text,
    specialty_id  int,
    department_id int,
    npi           text,
    active        boolean,
    hired_at      date
);

-- Provider moves recovered from encounters (Phase 3, dq/checks/19).
-- This table replaced an earlier view dq.provider_move; drop it if still there.
DROP VIEW IF EXISTS dq.provider_move;
CREATE TABLE IF NOT EXISTS staging.provider_move (
    provider_id       int  PRIMARY KEY,
    old_department_id int  NOT NULL,
    new_department_id int  NOT NULL,
    move_date         date NOT NULL,
    misfit_encounters int  NOT NULL,
    encounters        int  NOT NULL
);

TRUNCATE staging.patient, staging.encounter_map, staging.encounter, staging.billing_encounter,
         staging.billing_unattributed, staging.diagnosis, staging.procedure,
         staging.provider, staging.provider_move;

-- ---------------------------------------------------------------- patients
INSERT INTO staging.patient
SELECT p.patient_id,
       btrim(p.first_name),
       btrim(p.last_name),
       p.date_of_birth,
       coalesce(p.date_of_birth BETWEEN DATE '1900-01-01' AND x.extract_end, false),
       CASE lower(btrim(p.sex)) WHEN 'f' THEN 'Female' WHEN 'female' THEN 'Female'
                                WHEN 'm' THEN 'Male'   WHEN 'male'   THEN 'Male'
                                ELSE 'Unknown' END,    -- 1 / 2 / U / blank: no code book
       p.sex,
       p.city,
       p.region,
       p.registered_at,
       k.person_key,
       count(*) OVER (PARTITION BY k.person_key)
FROM clinical.patients p
CROSS JOIN (SELECT max(admission_date) AS extract_end FROM clinical.encounters) x
CROSS JOIN LATERAL (SELECT lower(btrim(p.first_name)) || '|' || lower(btrim(p.last_name)) || '|'
                           || coalesce(p.date_of_birth::text, '?') AS person_key) k;

-- ---------------------------------------------------------------- encounters
INSERT INTO staging.encounter_map
SELECT encounter_id,
       min(encounter_id) OVER (PARTITION BY patient_id, provider_id, department_id, visit_type,
                                            admission_date, discharge_date, admission_source,
                                            discharge_disposition, specialty_id)
FROM clinical.encounters;

INSERT INTO staging.encounter
SELECT e.encounter_id, e.patient_id, e.provider_id, e.department_id, e.specialty_id,
       e.visit_type, e.admission_date, e.discharge_date, e.admission_source, e.discharge_disposition,
       CASE WHEN e.discharge_date >= e.admission_date THEN e.discharge_date - e.admission_date END,
       coalesce(e.discharge_date < e.admission_date, false),
       e.discharge_date IS NULL,
       p.patient_id IS NULL,
       pr.provider_id IS NULL,
       coalesce(e.admission_date > d.died_on, false)
FROM clinical.encounters e
JOIN staging.encounter_map m ON m.source_encounter_id = e.encounter_id
                            AND m.encounter_id        = e.encounter_id      -- kept rows only
LEFT JOIN clinical.patients  p  ON p.patient_id   = e.patient_id
LEFT JOIN clinical.providers pr ON pr.provider_id = e.provider_id
LEFT JOIN (SELECT patient_id, min(coalesce(discharge_date, admission_date)) AS died_on
           FROM clinical.encounters WHERE discharge_disposition = 'expired'
           GROUP BY patient_id) d ON d.patient_id = e.patient_id;

-- ---------------------------------------------------------------- billing
-- Exact copies collapse via DISTINCT; bills of a duplicate encounter move to
-- the kept encounter. Status is derived from amounts, never taken from source.
INSERT INTO staging.billing_encounter
SELECT encounter_id,
       CASE WHEN count(DISTINCT payer_type) > 1 THEN 'mixed' ELSE min(payer_type) END,
       sum(charge_amount),
       sum(paid_amount),
       greatest(sum(charge_amount) - sum(paid_amount), 0),
       CASE WHEN sum(charge_amount) < 0               THEN 'refund_adjustment'
            WHEN sum(paid_amount)  > sum(charge_amount) THEN 'overpaid'
            WHEN sum(paid_amount)  = sum(charge_amount) THEN 'paid'
            WHEN sum(paid_amount)  = 0                  THEN 'outstanding'
            ELSE 'partially_paid' END,
       count(*),
       min(billed_at)
FROM (SELECT DISTINCT m.encounter_id, b.charge_amount, b.payer_type, b.billed_at,
                      b.paid_amount, b.payment_status
      FROM clinical.billing b
      JOIN staging.encounter_map m ON m.source_encounter_id = b.encounter_id) b
GROUP BY encounter_id;

INSERT INTO staging.billing_unattributed
SELECT b.billing_id, b.encounter_id, b.charge_amount, b.paid_amount, b.payer_type, b.billed_at
FROM clinical.billing b
WHERE NOT EXISTS (SELECT 1 FROM staging.encounter_map m WHERE m.source_encounter_id = b.encounter_id);

-- ---------------------------------------------------------------- diagnoses / procedures
-- ICD-10 written without its dot (N183) gets it back (N18.3).
INSERT INTO staging.diagnosis
SELECT m.encounter_id, c.code, min(d.icd10_description), bool_or(coalesce(d.is_primary, false)),
       min(d.diagnosed_at)
FROM clinical.diagnoses d
JOIN staging.encounter_map m ON m.source_encounter_id = d.encounter_id
CROSS JOIN LATERAL (SELECT upper(btrim(d.icd10_code)) AS raw) r
CROSS JOIN LATERAL (SELECT CASE WHEN r.raw ~ '^[A-Z][0-9]{2}[0-9A-Z]{1,4}$'
                                THEN left(r.raw, 3) || '.' || substr(r.raw, 4)
                                ELSE r.raw END AS code) c
GROUP BY m.encounter_id, c.code;

INSERT INTO staging.procedure
SELECT p.procedure_id, m.encounter_id, btrim(p.cpt_code), p.cpt_description, p.performed_at, p.provider_id
FROM clinical.procedures p
JOIN staging.encounter_map m ON m.source_encounter_id = p.encounter_id;

-- ---------------------------------------------------------------- providers
INSERT INTO staging.provider
SELECT provider_id, full_name, specialty_id, department_id, npi, active, hired_at
FROM clinical.providers;

-- Fitted move date per provider: the date that puts the fewest encounters on
-- the wrong side of "old department before, current department after".
INSERT INTO staging.provider_move
WITH e AS (
    SELECT e.provider_id, e.department_id, e.admission_date AS d,
           (e.department_id = p.department_id) AS is_cur
    FROM staging.encounter e
    JOIN staging.provider  p ON p.provider_id = e.provider_id
    WHERE e.department_id IS NOT NULL
),
per_day AS (
    SELECT provider_id, d,
           count(*) FILTER (WHERE is_cur)     AS cur_n,
           count(*) FILTER (WHERE NOT is_cur) AS old_n
    FROM e
    WHERE provider_id IN (SELECT provider_id FROM e GROUP BY 1 HAVING bool_or(NOT is_cur))
    GROUP BY 1, 2
),
scored AS (
    SELECT provider_id, d,
           coalesce(sum(cur_n) OVER before_d, 0)
             + sum(old_n) OVER (PARTITION BY provider_id) - coalesce(sum(old_n) OVER before_d, 0) AS misfit,
           sum(cur_n + old_n) OVER (PARTITION BY provider_id) AS encounters
    FROM per_day
    WINDOW before_d AS (PARTITION BY provider_id ORDER BY d ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING)
),
best AS (
    SELECT DISTINCT ON (provider_id) provider_id, d AS move_date, misfit, encounters
    FROM scored ORDER BY provider_id, misfit, d
)
SELECT b.provider_id, o.department_id, p.department_id, b.move_date, b.misfit, b.encounters
FROM best b
JOIN staging.provider p ON p.provider_id = b.provider_id
JOIN LATERAL (SELECT department_id FROM e WHERE e.provider_id = b.provider_id AND NOT e.is_cur
              GROUP BY 1 ORDER BY count(*) DESC, 1 LIMIT 1) o ON true;
