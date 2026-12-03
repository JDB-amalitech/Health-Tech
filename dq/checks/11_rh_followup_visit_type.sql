-- DQ 11  Readmission hole: which encounters count as a readmission?
-- Index stays followed within 30 days by an inpatient admission, versus by an
-- emergency visit only, or an outpatient visit only. The choice changes the rate.
WITH f AS (
    SELECT index_encounter_id,
           bool_or(followup_visit_type = 'inpatient') AS ip,
           bool_or(followup_visit_type = 'emergency') AS ed
    FROM dq.followup_30d GROUP BY 1
)
SELECT 'index stays with an INPATIENT readmission within 30 days' AS check_item,
       count(*) FILTER (WHERE ip) AS affected_rows, (SELECT count(*) FROM dq.index_stay) AS base_rows
FROM f
UNION ALL
SELECT 'index stays with an EMERGENCY return but no inpatient readmission',
       count(*) FILTER (WHERE ed AND NOT ip), (SELECT count(*) FROM dq.index_stay) FROM f
UNION ALL
SELECT 'index stays with an inpatient OR emergency return (rate if ED counts)',
       count(*) FILTER (WHERE ip OR ed), (SELECT count(*) FROM dq.index_stay) FROM f;
