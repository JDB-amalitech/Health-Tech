-- DQ 01  Duplicate keys
-- Every dq/*.sql returns: check_item, affected_rows, base_rows.
--
-- The primary keys are enforced by schema.sql, so a duplicated ID is
-- impossible (checked anyway, as proof). The real risk is the SAME FACT stored
-- twice under two different IDs, which inflates volumes and revenue.
-- affected_rows = the extra copies (a group of 3 identical rows counts 2).
WITH pk AS (
    SELECT 'patients'   AS t, count(*) - count(DISTINCT patient_id)   AS d, count(*) AS n FROM clinical.patients
    UNION ALL SELECT 'encounters', count(*) - count(DISTINCT encounter_id), count(*) FROM clinical.encounters
    UNION ALL SELECT 'diagnoses',  count(*) - count(DISTINCT diagnosis_id), count(*) FROM clinical.diagnoses
    UNION ALL SELECT 'procedures', count(*) - count(DISTINCT procedure_id), count(*) FROM clinical.procedures
    UNION ALL SELECT 'billing',    count(*) - count(DISTINCT billing_id),   count(*) FROM clinical.billing
)
SELECT 'duplicate primary key: ' || t AS check_item, d AS affected_rows, n AS base_rows
FROM pk

UNION ALL
SELECT 'encounters: same patient, provider, type, dates, source, disposition under 2+ encounter_ids',
       coalesce(sum(c - 1), 0), (SELECT count(*) FROM clinical.encounters)
FROM (SELECT count(*) AS c FROM clinical.encounters
      GROUP BY patient_id, provider_id, department_id, visit_type, admission_date,
               discharge_date, admission_source, discharge_disposition, specialty_id
      HAVING count(*) > 1) g

UNION ALL
SELECT 'billing: same encounter, amounts, payer, date, status under 2+ billing_ids',
       coalesce(sum(c - 1), 0), (SELECT count(*) FROM clinical.billing)
FROM (SELECT count(*) AS c FROM clinical.billing
      GROUP BY encounter_id, charge_amount, payer_type, billed_at, paid_amount, payment_status
      HAVING count(*) > 1) g

UNION ALL
SELECT 'diagnoses: same code recorded twice on one encounter',
       coalesce(sum(c - 1), 0), (SELECT count(*) FROM clinical.diagnoses)
FROM (SELECT count(*) AS c FROM clinical.diagnoses
      GROUP BY encounter_id, icd10_code
      HAVING count(*) > 1) g

UNION ALL
SELECT 'procedures: same code, same day recorded twice on one encounter',
       coalesce(sum(c - 1), 0), (SELECT count(*) FROM clinical.procedures)
FROM (SELECT count(*) AS c FROM clinical.procedures
      GROUP BY encounter_id, cpt_code, performed_at
      HAVING count(*) > 1) g;
