-- DQ 03  Duplicate people
-- Same first name + last name + date of birth (case and spaces ignored; key
-- built in reporting/01_staging.sql, exposed as dq.person by _base.sql) under
-- different patient_ids. Breaks distinct-patient counts, and a readmission
-- recorded under the "other" ID is invisible to a join on patient_id (17).
-- PRIVACY: person_key is made of raw personal data (name + date of birth).
-- It stays inside staging / reporting / dq, which only reporting_etl can read.
-- It is never in a dashboard view and must not be exported to any report;
-- the checks only ever return counts.
SELECT 'patient records that share name + date of birth with another patient_id' AS check_item,
       count(*) FILTER (WHERE records > 1) AS affected_rows, count(*) AS base_rows
FROM dq.person

UNION ALL
SELECT 'extra patient_ids (records beyond the first per person)',
       count(*) - count(DISTINCT person_key), count(*)
FROM dq.person

UNION ALL
SELECT 'encounters belonging to a duplicated person',
       count(*) FILTER (WHERE p.records > 1), count(*)
FROM clinical.encounters e LEFT JOIN dq.person p ON p.patient_id = e.patient_id;
