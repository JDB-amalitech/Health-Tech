-- DQ 15  Readmission hole: which specialty gets the blame, the one that
-- discharged the patient or the one that readmitted them? Counts how often
-- the two differ, i.e. how often the choice changes the answer.
SELECT 'inpatient readmissions where readmitting specialty <> discharging specialty' AS check_item,
       count(DISTINCT index_encounter_id)
           FILTER (WHERE followup_specialty_id IS DISTINCT FROM index_specialty_id) AS affected_rows,
       count(DISTINCT index_encounter_id) AS base_rows
FROM dq.followup_30d
WHERE followup_visit_type = 'inpatient';
