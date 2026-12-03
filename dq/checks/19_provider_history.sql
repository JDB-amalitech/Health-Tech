-- DQ 19  How much provider department history can be recovered?
-- providers.department_id is the CURRENT department only. The only history is
-- encounters.department_id, recorded from the system upgrade (2025-07-01).
-- Feeds dim_provider (Type 2) design: see docs/8_decision_notes.md (ADR-5)
SELECT 'providers seen in 2+ departments (since the upgrade)' AS check_item,
       count(*) FILTER (WHERE depts > 1) AS affected_rows, count(*) AS base_rows
FROM (SELECT p.provider_id, count(DISTINCT e.department_id) AS depts
      FROM clinical.providers p
      LEFT JOIN clinical.encounters e ON e.provider_id = p.provider_id AND e.department_id IS NOT NULL
      GROUP BY p.provider_id) s

UNION ALL
SELECT 'encounters whose department differs from the provider''s current department',
       count(*) FILTER (WHERE e.department_id <> p.department_id), count(*)
FROM clinical.encounters e JOIN clinical.providers p ON p.provider_id = e.provider_id
WHERE e.department_id IS NOT NULL

UNION ALL
SELECT 'providers whose most recent encounter department = current department (consistency)',
       count(*) FILTER (WHERE l.department_id = p.department_id), count(*)
FROM clinical.providers p
JOIN LATERAL (SELECT department_id FROM clinical.encounters e
              WHERE e.provider_id = p.provider_id AND e.department_id IS NOT NULL
              ORDER BY admission_date DESC, encounter_id DESC LIMIT 1) l ON true

UNION ALL
SELECT 'movers whose old/new department periods do NOT overlap (clean first/last split)',
       count(*) FILTER (WHERE old_last < new_first), count(*)
FROM (SELECT m.provider_id,
             max(e.admission_date) FILTER (WHERE e.department_id = m.old_department_id) AS old_last,
             min(e.admission_date) FILTER (WHERE e.department_id = m.new_department_id) AS new_first
      FROM staging.provider_move m
      JOIN clinical.encounters e ON e.provider_id = m.provider_id AND e.department_id IS NOT NULL
      GROUP BY m.provider_id) s

UNION ALL
SELECT 'movers'' encounters on the wrong side of the fitted move date (covering / unexplained)',
       coalesce(sum(misfit_encounters), 0), coalesce(sum(encounters), 0)
FROM staging.provider_move

UNION ALL
SELECT 'movers fitted with < 10% of their encounters unexplained (high confidence)',
       count(*) FILTER (WHERE misfit_encounters < 0.10 * encounters), count(*)
FROM staging.provider_move

UNION ALL
SELECT 'encounters with no department recorded (before the upgrade: history lost)',
       count(*) FILTER (WHERE department_id IS NULL), count(*)
FROM clinical.encounters;
