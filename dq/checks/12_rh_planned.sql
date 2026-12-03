-- DQ 12  Readmission hole: planned readmissions (chemotherapy, staged surgery)
-- are not failures of care. The only signal in the data is the index stay's
-- discharge_disposition = 'planned_readmission'.
SELECT 'index stays discharged as planned_readmission' AS check_item,
       count(*) FILTER (WHERE discharge_disposition = 'planned_readmission') AS affected_rows,
       count(*) AS base_rows
FROM dq.index_stay
UNION ALL
SELECT 'inpatient readmissions that follow a planned_readmission discharge (would be counted as failures)',
       count(DISTINCT index_encounter_id) FILTER (WHERE index_disposition = 'planned_readmission'),
       count(DISTINCT index_encounter_id)
FROM dq.followup_30d WHERE followup_visit_type = 'inpatient';
