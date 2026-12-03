-- DQ 20  Reporting-layer integrity (runs after every refresh)
-- Replaces row-by-row FOREIGN KEYs on facts/bridges (see reporting/03_facts.sql)
-- with one set-based check per key. Every affected_rows here must be 0.
-- Also proves the grain: revenue in the fact = revenue in de-duplicated source.
SELECT 'fact_encounter keys missing from their dimension' AS check_item,
       count(*) FILTER (WHERE p.patient_key IS NULL OR v.provider_key IS NULL OR s.specialty_key IS NULL
                          OR d.department_key IS NULL OR t.visit_type_key IS NULL
                          OR a.date_key IS NULL OR c.date_key IS NULL) AS affected_rows,
       count(*) AS base_rows
FROM reporting.fact_encounter f
LEFT JOIN reporting.dim_patient    p ON p.patient_key    = f.patient_key
LEFT JOIN reporting.dim_provider   v ON v.provider_key   = f.provider_key
LEFT JOIN reporting.dim_specialty  s ON s.specialty_key  = f.specialty_key
LEFT JOIN reporting.dim_department d ON d.department_key = f.department_key
LEFT JOIN reporting.dim_visit_type t ON t.visit_type_key = f.visit_type_key
LEFT JOIN reporting.dim_date       a ON a.date_key       = f.admission_date_key
LEFT JOIN reporting.dim_date       c ON c.date_key       = f.discharge_date_key

UNION ALL
SELECT 'bridge_encounter_diagnosis rows with no fact or no diagnosis',
       count(*) FILTER (WHERE f.encounter_key IS NULL OR d.diagnosis_key IS NULL), count(*)
FROM reporting.bridge_encounter_diagnosis b
LEFT JOIN reporting.fact_encounter f ON f.encounter_key = b.encounter_key
LEFT JOIN reporting.dim_diagnosis  d ON d.diagnosis_key = b.diagnosis_key

UNION ALL
SELECT 'bridge_encounter_procedure rows with no fact, procedure or provider',
       count(*) FILTER (WHERE f.encounter_key IS NULL OR p.procedure_key IS NULL OR v.provider_key IS NULL), count(*)
FROM reporting.bridge_encounter_procedure b
LEFT JOIN reporting.fact_encounter f ON f.encounter_key = b.encounter_key
LEFT JOIN reporting.dim_procedure  p ON p.procedure_key = b.procedure_key
LEFT JOIN reporting.dim_provider   v ON v.provider_key  = b.provider_key

UNION ALL
SELECT 'encounters linked to the unknown provider version (-1)',
       count(*) FILTER (WHERE provider_key = -1), count(*)
FROM reporting.fact_encounter

UNION ALL
SELECT 'dim_provider: providers without exactly 1 current version, or with overlapping versions',
       count(*) FILTER (WHERE currents <> 1 OR n_overlaps > 0), count(*)
FROM (SELECT provider_id,
             count(*) FILTER (WHERE is_current)            AS currents,
             count(*) FILTER (WHERE valid_from <= prev_to) AS n_overlaps
      FROM (SELECT provider_id, is_current, valid_from,
                   lag(valid_to) OVER (PARTITION BY provider_id ORDER BY valid_from) AS prev_to
            FROM reporting.dim_provider) v
      GROUP BY provider_id) x

UNION ALL
SELECT 'revenue: fact + unattributed differs from de-duplicated source (cents)',
       abs(round(100 * ((SELECT coalesce(sum(charge_amount), 0) FROM reporting.fact_encounter)
                      + (SELECT coalesce(sum(charge_amount), 0) FROM staging.billing_unattributed)
                      - (SELECT sum(charge_amount) FROM (SELECT DISTINCT b.charge_amount, b.payer_type,
                                b.billed_at, b.paid_amount, b.payment_status,
                                coalesce(m.encounter_id, -b.billing_id) AS enc
                             FROM clinical.billing b
                             LEFT JOIN staging.encounter_map m ON m.source_encounter_id = b.encounter_id) s))))::bigint,
       round(100 * (SELECT sum(charge_amount) FROM clinical.billing))::bigint;
