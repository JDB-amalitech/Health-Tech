-- DQ 10  Provider vs department vs specialty
-- Specialty attribution can come from three places that may disagree:
--   providers.specialty_id, providers.department_id (CURRENT only, no history),
--   and encounters.specialty_id / department_id (denormalised, front-end written).
SELECT 'providers: specialty name differs from their department''s name' AS check_item,
       count(*) FILTER (WHERE s.specialty_name IS DISTINCT FROM d.department_name) AS affected_rows,
       count(*) AS base_rows
FROM clinical.providers p
LEFT JOIN clinical.specialties s ON s.specialty_id = p.specialty_id
LEFT JOIN clinical.departments d ON d.department_id = p.department_id

UNION ALL
SELECT 'encounters: specialty_id differs from the provider''s specialty_id',
       count(*) FILTER (WHERE e.specialty_id IS DISTINCT FROM p.specialty_id), count(*)
FROM clinical.encounters e JOIN clinical.providers p ON p.provider_id = e.provider_id

UNION ALL
SELECT 'encounters: department_id set but differs from the provider''s current department',
       count(*) FILTER (WHERE e.department_id IS NOT NULL AND e.department_id <> p.department_id), count(*)
FROM clinical.encounters e JOIN clinical.providers p ON p.provider_id = e.provider_id

UNION ALL
SELECT 'encounters: department name differs from the encounter''s specialty name',
       count(*) FILTER (WHERE d.department_name IS DISTINCT FROM s.specialty_name), count(*)
FROM clinical.encounters e
JOIN clinical.departments d ON d.department_id = e.department_id
LEFT JOIN clinical.specialties s ON s.specialty_id = e.specialty_id

UNION ALL
SELECT 'encounters: department_id NULL',
       count(*) FILTER (WHERE department_id IS NULL), count(*)
FROM clinical.encounters

UNION ALL
SELECT 'encounters: department_id NULL after the upgrade date (first non-NULL admission)',
       count(*) FILTER (WHERE department_id IS NULL
                          AND admission_date >= (SELECT min(admission_date) FROM clinical.encounters
                                                 WHERE department_id IS NOT NULL)), count(*)
FROM clinical.encounters;
