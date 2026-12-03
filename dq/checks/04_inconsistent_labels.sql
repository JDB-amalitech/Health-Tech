-- DQ 04  Inconsistent labels
-- (a) For every categorical text column: rows whose category is spelled more
--     than one way once case and surrounding spaces are ignored
--     ('Inpatient' / 'inpatient ' / 'INPATIENT'). These split one category.
-- (b) patients.sex needs a real mapping (F / f / Female, 1 / 2, U, blank),
--     not just lower(trim()).
-- Note: lowercase snake_case values (home_health, self_pay) are a display
-- issue only. They do not split a category, so they are not counted here.
WITH v AS (
    SELECT 'encounters.visit_type' AS col, visit_type AS val FROM clinical.encounters
    UNION ALL SELECT 'encounters.admission_source',      admission_source      FROM clinical.encounters
    UNION ALL SELECT 'encounters.discharge_disposition', discharge_disposition FROM clinical.encounters
    UNION ALL SELECT 'billing.payer_type',               payer_type            FROM clinical.billing
    UNION ALL SELECT 'billing.payment_status',           payment_status        FROM clinical.billing
    UNION ALL SELECT 'patients.sex',                     sex                   FROM clinical.patients
    UNION ALL SELECT 'patients.region',                  region                FROM clinical.patients
    UNION ALL SELECT 'patients.city',                    city                  FROM clinical.patients
    UNION ALL SELECT 'departments.department_name',      department_name       FROM clinical.departments
    UNION ALL SELECT 'specialties.specialty_name',       specialty_name        FROM clinical.specialties
),
g AS (
    SELECT col, lower(btrim(val)) AS norm, count(DISTINCT val) AS spellings, count(*) AS n
    FROM v GROUP BY col, lower(btrim(val))
)
SELECT col || ': rows in a category spelled 2+ ways' AS check_item,
       coalesce(sum(n) FILTER (WHERE spellings > 1), 0) AS affected_rows,
       sum(n) AS base_rows
FROM g
GROUP BY col

UNION ALL
SELECT 'patients.sex: not already Female/Male (needs mapping or is unknown)',
       count(*) FILTER (WHERE sex IS NULL OR sex NOT IN ('Female', 'Male')), count(*)
FROM clinical.patients

UNION ALL
SELECT 'patients.sex: no usable value (NULL, blank, U, or numeric 1/2 with no code book)',
       count(*) FILTER (WHERE sex IS NULL OR btrim(sex) IN ('', 'U', 'u', '1', '2')), count(*)
FROM clinical.patients;
