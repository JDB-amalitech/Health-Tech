-- DQ 13  Readmission hole: transfers. A discharge and a new admission on the
-- same day may be one continuous stay split across two records.
SELECT 'inpatient readmissions starting the SAME day as the index discharge' AS check_item,
       count(DISTINCT index_encounter_id) FILTER (WHERE gap_days = 0) AS affected_rows,
       count(DISTINCT index_encounter_id) AS base_rows
FROM dq.followup_30d WHERE followup_visit_type = 'inpatient'
UNION ALL
SELECT 'inpatient readmissions after an index stay discharged as transferred',
       count(DISTINCT index_encounter_id) FILTER (WHERE index_disposition = 'transferred'),
       count(DISTINCT index_encounter_id)
FROM dq.followup_30d WHERE followup_visit_type = 'inpatient';
