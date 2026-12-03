-- DQ 05  Impossible dates
-- "Future" is measured against the end of the extract (latest admission), not
-- today's clock, so the check gives the same answer whenever it is run.
WITH x AS (SELECT max(admission_date) AS extract_end FROM clinical.encounters)

SELECT 'encounters: discharge_date before admission_date' AS check_item,
       count(*) FILTER (WHERE discharge_date < admission_date) AS affected_rows, count(*) AS base_rows
FROM clinical.encounters

UNION ALL
SELECT 'encounters: admission or discharge after the extract end',
       count(*) FILTER (WHERE admission_date > x.extract_end OR discharge_date > x.extract_end), count(*)
FROM clinical.encounters, x

UNION ALL
SELECT 'encounters: patient born after the admission date',
       count(*) FILTER (WHERE p.date_of_birth > e.admission_date), count(*)
FROM clinical.encounters e JOIN clinical.patients p ON p.patient_id = e.patient_id

UNION ALL
SELECT 'patients: date_of_birth after the extract end',
       count(*) FILTER (WHERE date_of_birth > x.extract_end), count(*)
FROM clinical.patients, x

UNION ALL
SELECT 'patients: date_of_birth before 1900 (age 125+)',
       count(*) FILTER (WHERE date_of_birth < DATE '1900-01-01'), count(*)
FROM clinical.patients

UNION ALL
SELECT 'patients: registered before they were born',
       count(*) FILTER (WHERE registered_at < date_of_birth), count(*)
FROM clinical.patients

UNION ALL
SELECT 'diagnoses: diagnosed_at outside the encounter''s admission-discharge window',
       count(*) FILTER (WHERE d.diagnosed_at < e.admission_date
                           OR d.diagnosed_at > coalesce(e.discharge_date, x.extract_end)), count(*)
FROM clinical.diagnoses d JOIN clinical.encounters e ON e.encounter_id = d.encounter_id, x

UNION ALL
SELECT 'procedures: performed_at outside the encounter''s admission-discharge window',
       count(*) FILTER (WHERE p.performed_at < e.admission_date
                           OR p.performed_at > coalesce(e.discharge_date, x.extract_end)), count(*)
FROM clinical.procedures p JOIN clinical.encounters e ON e.encounter_id = p.encounter_id, x

UNION ALL
SELECT 'billing: billed_at before the admission date',
       count(*) FILTER (WHERE b.billed_at < e.admission_date), count(*)
FROM clinical.billing b JOIN clinical.encounters e ON e.encounter_id = b.encounter_id

UNION ALL
SELECT 'providers: hired_at after the extract end',
       count(*) FILTER (WHERE hired_at > x.extract_end), count(*)
FROM clinical.providers, x;
