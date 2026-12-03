-- DQ 18  Readmission definition waterfall
-- How the 30-day readmission rate moves as each hole (checks 11-17) is closed,
-- one decision at a time, cumulative. affected_rows = readmitted index stays,
-- base_rows = index stays in the denominator. Rate = affected / base.
--
-- Decisions applied (see docs/2_data_problems.md):
--   S0 naive    : every closed inpatient stay; any inpatient return 0-30 days
--   S1 deaths   : drop index stays discharged as expired
--   S2 censor   : drop index stays discharged in the last 30 days of the extract
--   S3 planned  : a return after a planned_readmission discharge is not counted
--   S4 same-day : a return on the discharge day is a continuation, not counted
--   S5 people   : look for the return under every patient_id of the same person
WITH x AS (SELECT max(admission_date) AS extract_end FROM clinical.encounters),
idx AS (
    SELECT i.*, p.person_key,
           (i.discharge_disposition = 'expired')            AS is_dead,
           (i.discharge_date > x.extract_end - 30)           AS is_censored,
           (i.discharge_disposition = 'planned_readmission') AS is_planned
    FROM dq.index_stay i CROSS JOIN x
    LEFT JOIN dq.person p ON p.patient_id = i.patient_id
),
ret AS (   -- per index stay: which kinds of inpatient return exist
    SELECT i.encounter_id,
           bool_or(r.patient_id = i.patient_id)                                   AS any_same_id,
           bool_or(r.patient_id = i.patient_id AND r.admission_date > i.discharge_date) AS later_same_id,
           bool_or(r.admission_date > i.discharge_date)                           AS later_any_id
    FROM idx i
    JOIN dq.person rp ON rp.person_key = i.person_key
    JOIN clinical.encounters r
      ON r.patient_id      = rp.patient_id
     AND r.encounter_id   <> i.encounter_id
     AND r.visit_type      = 'inpatient'
     AND r.admission_date >= i.discharge_date
     AND r.admission_date <= i.discharge_date + 30
    GROUP BY i.encounter_id
),
s AS (SELECT i.*, coalesce(r.any_same_id, false) AS any_same_id,
             coalesce(r.later_same_id, false) AS later_same_id,
             coalesce(r.later_any_id, false)  AS later_any_id
      FROM idx i LEFT JOIN ret r ON r.encounter_id = i.encounter_id)

SELECT 'S0 naive: all closed inpatient stays, any inpatient return' AS check_item,
       count(*) FILTER (WHERE any_same_id) AS affected_rows, count(*) AS base_rows FROM s
UNION ALL
SELECT 'S1 + drop index stays where the patient died',
       count(*) FILTER (WHERE any_same_id), count(*) FROM s WHERE NOT is_dead
UNION ALL
SELECT 'S2 + drop stays discharged in the last 30 days (incomplete window)',
       count(*) FILTER (WHERE any_same_id), count(*) FROM s WHERE NOT is_dead AND NOT is_censored
UNION ALL
SELECT 'S3 + returns after a planned_readmission discharge not counted',
       count(*) FILTER (WHERE any_same_id AND NOT is_planned), count(*)
FROM s WHERE NOT is_dead AND NOT is_censored
UNION ALL
SELECT 'S4 + same-day returns treated as one continuous stay',
       count(*) FILTER (WHERE later_same_id AND NOT is_planned), count(*)
FROM s WHERE NOT is_dead AND NOT is_censored
UNION ALL
SELECT 'S5 + returns found under a duplicate patient_id of the same person',
       count(*) FILTER (WHERE later_any_id AND NOT is_planned), count(*)
FROM s WHERE NOT is_dead AND NOT is_censored;
