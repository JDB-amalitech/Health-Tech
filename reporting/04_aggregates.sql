-- 04_aggregates.sql - pre-computed tables for the four questions (ADR-3).
-- Materialized views, each with a UNIQUE index so 05_refresh.sql can use
-- REFRESH MATERIALIZED VIEW CONCURRENTLY: readers are never blocked.
-- Created WITH NO DATA here; 05_refresh.sql fills them.
--
-- Distinct patients cannot be added up: 3 monthly counts do not give the
-- quarterly count (one person can appear in all 3 months). So distinct
-- patients are stored ONLY at the grain leadership asks for: month x
-- specialty x visit type. Any other grain needs its own view.

-- Q3: monthly activity by specialty and visit type.
CREATE MATERIALIZED VIEW IF NOT EXISTS reporting.mv_monthly_volume AS
SELECT ad.month_start,
       f.specialty_key,
       f.visit_type_key,
       count(*)                                                  AS encounters,
       count(DISTINCT p.person_key)                              AS distinct_patients,  -- NOT additive
       count(*) FILTER (WHERE f.patient_key = -1)                AS encounters_unknown_patient,
       sum(f.length_of_stay_days)                                AS total_los_days
FROM reporting.fact_encounter f
JOIN reporting.dim_date    ad ON ad.date_key   = f.admission_date_key
JOIN reporting.dim_patient p  ON p.patient_key = f.patient_key
GROUP BY 1, 2, 3
WITH NO DATA;
CREATE UNIQUE INDEX IF NOT EXISTS mv_monthly_volume_uk
    ON reporting.mv_monthly_volume (month_start, specialty_key, visit_type_key);

-- Q1: one row per index discharge with its readmitted_30d flag.
-- Definition (docs/2_data_problems.md, waterfall S0-S5):
--   index stay  = closed inpatient stay, valid dates, not expired, discharged at
--                 least 30 days before the extract end;
--   readmission = the first inpatient admission of the SAME PERSON (person_key)
--                 1-30 days after discharge; not counted after a
--                 planned_readmission discharge. Blame = discharging specialty.
CREATE MATERIALIZED VIEW IF NOT EXISTS reporting.fact_readmission AS
WITH inpatient AS (
    SELECT f.encounter_key, f.patient_key, p.person_key, f.specialty_key, f.department_key,
           f.provider_key, f.discharge_disposition, f.dq_dates_invalid,
           ad.date AS admission_date, dd.date AS discharge_date
    FROM reporting.fact_encounter f
    JOIN reporting.dim_visit_type v  ON v.visit_type_key = f.visit_type_key AND v.visit_type = 'inpatient'
    JOIN reporting.dim_patient    p  ON p.patient_key    = f.patient_key
    JOIN reporting.dim_date       ad ON ad.date_key      = f.admission_date_key
    JOIN reporting.dim_date       dd ON dd.date_key      = f.discharge_date_key
),
index_stay AS (
    SELECT i.*
    FROM inpatient i
    WHERE i.discharge_date IS NOT NULL
      AND NOT i.dq_dates_invalid
      AND i.discharge_disposition IS DISTINCT FROM 'expired'
      AND i.discharge_date <= (SELECT max(admission_date) FROM inpatient) - 30
),
first_return AS (
    SELECT DISTINCT ON (i.encounter_key)
           i.encounter_key, r.encounter_key AS readmission_encounter_key,
           r.specialty_key AS readmitting_specialty_key, r.admission_date - i.discharge_date AS days
    FROM index_stay i
    JOIN inpatient r ON r.person_key      = i.person_key      -- NULL (unknown patient) never matches
                    AND r.encounter_key  <> i.encounter_key
                    AND r.admission_date  > i.discharge_date
                    AND r.admission_date <= i.discharge_date + 30
    ORDER BY i.encounter_key, r.admission_date, r.encounter_key
)
SELECT i.encounter_key                                         AS index_encounter_key,
       i.patient_key,
       i.specialty_key                                         AS discharging_specialty_key,
       i.department_key,
       i.provider_key,
       i.discharge_date,
       date_trunc('month', i.discharge_date)::date             AS discharge_month,
       (i.discharge_disposition = 'planned_readmission')       AS planned_discharge,
       (r.encounter_key IS NOT NULL
        AND i.discharge_disposition IS DISTINCT FROM 'planned_readmission') AS readmitted_30d,
       r.readmission_encounter_key,
       r.readmitting_specialty_key,
       r.days                                                  AS days_to_readmission
FROM index_stay i
LEFT JOIN first_return r ON r.encounter_key = i.encounter_key
WITH NO DATA;
CREATE UNIQUE INDEX IF NOT EXISTS fact_readmission_uk ON reporting.fact_readmission (index_encounter_key);
CREATE INDEX IF NOT EXISTS fact_readmission_month_idx
    ON reporting.fact_readmission (discharge_month, discharging_specialty_key);

-- Q2: diagnosis-procedure pairs per month and specialty (counts only, no money).
CREATE MATERIALIZED VIEW IF NOT EXISTS reporting.mv_dx_px_pairs AS
SELECT ad.month_start, x.specialty_key, x.diagnosis_key, x.procedure_key,
       count(*) AS encounters
FROM reporting.fact_encounter_dx_px x
JOIN reporting.dim_date ad ON ad.date_key = x.admission_date_key
GROUP BY 1, 2, 3, 4
WITH NO DATA;
CREATE UNIQUE INDEX IF NOT EXISTS mv_dx_px_pairs_uk
    ON reporting.mv_dx_px_pairs (month_start, specialty_key, diagnosis_key, procedure_key);

-- Q4: monthly revenue by specialty and payer. Bills whose encounter does not
-- exist are included as specialty -1, attributed = false, so totals reconcile.
CREATE MATERIALIZED VIEW IF NOT EXISTS reporting.mv_monthly_revenue AS
SELECT ad.month_start, f.specialty_key, coalesce(f.payer_type, 'unbilled') AS payer_type,
       true                              AS attributed,
       count(*)                          AS encounters,
       count(*) FILTER (WHERE f.billing_line_count > 0) AS billed_encounters,
       coalesce(sum(f.charge_amount), 0)       AS charge_amount,
       coalesce(sum(f.paid_amount), 0)         AS paid_amount,
       coalesce(sum(f.outstanding_amount), 0)  AS outstanding_amount
FROM reporting.fact_encounter f
JOIN reporting.dim_date ad ON ad.date_key = f.admission_date_key
GROUP BY 1, 2, 3
UNION ALL
SELECT date_trunc('month', u.billed_at)::date, -1, u.payer_type, false,
       0, count(*), sum(u.charge_amount), sum(u.paid_amount),
       sum(greatest(u.charge_amount - u.paid_amount, 0))
FROM staging.billing_unattributed u
GROUP BY 1, 3
WITH NO DATA;
CREATE UNIQUE INDEX IF NOT EXISTS mv_monthly_revenue_uk
    ON reporting.mv_monthly_revenue (month_start, specialty_key, payer_type, attributed);

-- ======================================================================
-- THE DASHBOARD: what people look at. Schema "dashboard", read-only.
-- One view per leadership question, with names instead of ID numbers.
-- Report users (role dashboard_reader) can see these four views and nothing
-- else: not the clinical tables, not staging, not the reporting internals.
-- The views run with their owner's rights, so readers need no other access.
-- Always as fresh as the last nightly refresh.
-- ======================================================================

DROP VIEW IF EXISTS reporting.v_q1_readmission, reporting.v_q2_dx_px_pairs,
                    reporting.v_q3_monthly_activity, reporting.v_q4_monthly_revenue;   -- earlier names

-- Q1 Which specialties keep readmitting patients? One row per month x discharging specialty.
CREATE OR REPLACE VIEW dashboard.q1_readmissions_by_specialty AS
SELECT r.discharge_month                                         AS month,
       s.specialty_name                                          AS discharging_specialty,
       count(*)                                                  AS discharges,
       count(*) FILTER (WHERE r.readmitted_30d)                  AS readmitted_within_30_days,
       round(100.0 * count(*) FILTER (WHERE r.readmitted_30d) / nullif(count(*), 0), 2) AS readmission_rate_pct,
       count(*) FILTER (WHERE r.planned_discharge)               AS planned_returns_not_counted
FROM reporting.fact_readmission r
JOIN reporting.dim_specialty s ON s.specialty_key = r.discharging_specialty_key
GROUP BY 1, 2;

-- Q2 What conditions and treatments go together? One row per diagnosis x procedure.
CREATE OR REPLACE VIEW dashboard.q2_conditions_and_treatments AS
SELECT dg.icd10_code        AS diagnosis_code,
       dg.icd10_description AS diagnosis,
       pr.cpt_code          AS procedure_code,
       pr.cpt_description   AS procedure,
       sum(x.encounters)    AS visits_with_both      -- safe: each visit sits in one month
FROM reporting.mv_dx_px_pairs x
JOIN reporting.dim_diagnosis dg ON dg.diagnosis_key = x.diagnosis_key
JOIN reporting.dim_procedure pr ON pr.procedure_key = x.procedure_key
GROUP BY 1, 2, 3, 4;

-- Q3 How busy is each specialty, month by month? One row per month x specialty x visit type.
-- distinct_patients must NOT be added across months (one person can visit in many months).
CREATE OR REPLACE VIEW dashboard.q3_specialty_activity_by_month AS
SELECT v.month_start       AS month,
       s.specialty_name    AS specialty,
       t.label             AS visit_type,
       v.encounters        AS visits,
       v.distinct_patients AS distinct_patients
FROM reporting.mv_monthly_volume v
JOIN reporting.dim_specialty  s ON s.specialty_key  = v.specialty_key
JOIN reporting.dim_visit_type t ON t.visit_type_key = v.visit_type_key;

-- Q4 Where does the money come from? One row per month x specialty.
-- Bills whose visit does not exist appear under specialty 'Unknown'.
CREATE OR REPLACE VIEW dashboard.q4_revenue_by_specialty_by_month AS
SELECT r.month_start               AS month,
       s.specialty_name            AS specialty,
       sum(r.charge_amount)        AS charged,
       sum(r.paid_amount)          AS collected,
       sum(r.outstanding_amount)   AS outstanding
FROM reporting.mv_monthly_revenue r
JOIN reporting.dim_specialty s ON s.specialty_key = r.specialty_key
GROUP BY 1, 2;

-- Read access: the dashboard only.
REVOKE ALL ON ALL TABLES IN SCHEMA reporting FROM dashboard_reader;
REVOKE USAGE ON SCHEMA reporting FROM dashboard_reader;
GRANT SELECT ON ALL TABLES IN SCHEMA dashboard TO dashboard_reader;
