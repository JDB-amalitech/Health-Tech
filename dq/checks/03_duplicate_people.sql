-- DQ 03  Duplicate people
-- Same first name + last name + date of birth (case and spaces ignored, see
-- dq.person in _base.sql) under different patient_ids. Breaks distinct-patient
-- counts, and a readmission recorded under the "other" ID is invisible to a
-- join on patient_id (quantified in 17).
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
