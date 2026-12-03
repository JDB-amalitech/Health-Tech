-- DQ 02  Orphans (foreign keys that point at nothing)
-- The schema has no foreign keys, so nothing stops these. An inner join drops
-- orphan rows silently; a left join keeps them with NULL attributes.
SELECT 'encounters.patient_id not in patients' AS check_item,
       count(*) FILTER (WHERE p.patient_id IS NULL) AS affected_rows, count(*) AS base_rows
FROM clinical.encounters e LEFT JOIN clinical.patients p ON p.patient_id = e.patient_id

UNION ALL
SELECT 'encounters.provider_id not in providers',
       count(*) FILTER (WHERE p.provider_id IS NULL), count(*)
FROM clinical.encounters e LEFT JOIN clinical.providers p ON p.provider_id = e.provider_id

UNION ALL
SELECT 'encounters.department_id (when set) not in departments',
       count(*) FILTER (WHERE e.department_id IS NOT NULL AND d.department_id IS NULL), count(*)
FROM clinical.encounters e LEFT JOIN clinical.departments d ON d.department_id = e.department_id

UNION ALL
SELECT 'encounters.specialty_id not in specialties',
       count(*) FILTER (WHERE s.specialty_id IS NULL), count(*)
FROM clinical.encounters e LEFT JOIN clinical.specialties s ON s.specialty_id = e.specialty_id

UNION ALL
SELECT 'diagnoses.encounter_id not in encounters',
       count(*) FILTER (WHERE e.encounter_id IS NULL), count(*)
FROM clinical.diagnoses x LEFT JOIN clinical.encounters e ON e.encounter_id = x.encounter_id

UNION ALL
SELECT 'procedures.encounter_id not in encounters',
       count(*) FILTER (WHERE e.encounter_id IS NULL), count(*)
FROM clinical.procedures x LEFT JOIN clinical.encounters e ON e.encounter_id = x.encounter_id

UNION ALL
SELECT 'procedures.provider_id not in providers',
       count(*) FILTER (WHERE p.provider_id IS NULL), count(*)
FROM clinical.procedures x LEFT JOIN clinical.providers p ON p.provider_id = x.provider_id

UNION ALL
SELECT 'billing.encounter_id not in encounters',
       count(*) FILTER (WHERE e.encounter_id IS NULL), count(*)
FROM clinical.billing x LEFT JOIN clinical.encounters e ON e.encounter_id = x.encounter_id

UNION ALL
SELECT 'billing: charge_amount on orphan rows (money, not rows)',
       coalesce(round(sum(x.charge_amount) FILTER (WHERE e.encounter_id IS NULL)), 0)::bigint,
       round(sum(x.charge_amount))::bigint
FROM clinical.billing x LEFT JOIN clinical.encounters e ON e.encounter_id = x.encounter_id

UNION ALL
SELECT 'providers.specialty_id not in specialties',
       count(*) FILTER (WHERE s.specialty_id IS NULL), count(*)
FROM clinical.providers p LEFT JOIN clinical.specialties s ON s.specialty_id = p.specialty_id

UNION ALL
SELECT 'providers.department_id not in departments',
       count(*) FILTER (WHERE d.department_id IS NULL), count(*)
FROM clinical.providers p LEFT JOIN clinical.departments d ON d.department_id = p.department_id;
