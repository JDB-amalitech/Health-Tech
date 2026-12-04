-- DQ 11  Readmission hole: which encounters count as a readmission?
-- Index stays followed within 30 days by an inpatient admission, versus by an
-- emergency visit only. The choice changes the rate.
-- Counts are per INDEX STAY, not per follow-up visit: bool_or collapses all
-- follow-ups of one stay into "had an inpatient return" / "had an ED return".
-- Rows 1 and 2 are mutually exclusive (a stay with both counts only in row 1),
-- and row 3 = row 1 + row 2.
WITH per_stay AS (
    SELECT index_encounter_id,
           bool_or(followup_visit_type = 'inpatient') AS has_inpatient,
           bool_or(followup_visit_type = 'emergency') AS has_emergency
    FROM dq.followup_30d GROUP BY 1
)
SELECT 'index stays with an INPATIENT readmission within 30 days' AS check_item,
       count(*) FILTER (WHERE has_inpatient) AS affected_rows, (SELECT count(*) FROM dq.index_stay) AS base_rows
FROM per_stay
UNION ALL
SELECT 'index stays with an EMERGENCY return but no inpatient readmission',
       count(*) FILTER (WHERE has_emergency AND NOT has_inpatient), (SELECT count(*) FROM dq.index_stay) FROM per_stay
UNION ALL
SELECT 'index stays with an inpatient OR emergency return (rate if ED counts)',
       count(*) FILTER (WHERE has_inpatient OR has_emergency), (SELECT count(*) FROM dq.index_stay) FROM per_stay;
