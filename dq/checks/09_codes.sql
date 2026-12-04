-- DQ 09  Diagnosis and procedure codes
-- There is no ICD-10 or CPT reference table in the extract, so "valid" means:
-- matches the published code format, and has exactly one description.
-- ICD-10-CM format: letter, 2 digits, then optionally a dot and 1-4 characters
-- (I10, N18.3, S72.001A). CPT: exactly 5 digits.
-- Limitation: a code that passes is well-formed, NOT proven to exist in the
-- official ICD-10 / CPT lists. That needs a reference table the extract lacks.
SELECT 'diagnoses: icd10_code not in dotted ICD-10 format' AS check_item,
       count(*) FILTER (WHERE icd10_code !~ '^[A-Z][0-9]{2}(\.[0-9A-Z]{1,4})?$') AS affected_rows,
       count(*) AS base_rows
FROM clinical.diagnoses

UNION ALL
SELECT 'diagnoses: icd10_code is a valid code with the dot missing (N183 for N18.3)',
       count(*) FILTER (WHERE icd10_code ~ '^[A-Z][0-9]{2}[0-9A-Z]{1,4}$'), count(*)
FROM clinical.diagnoses

UNION ALL
SELECT 'diagnoses: icd10_code missing or blank',
       count(*) FILTER (WHERE icd10_code IS NULL OR btrim(icd10_code) = ''), count(*)
FROM clinical.diagnoses

UNION ALL
SELECT 'diagnoses: distinct code strings that are a spelling variant of another (codes, not rows)',
       count(DISTINCT icd10_code) - count(DISTINCT replace(icd10_code, '.', '')), count(DISTINCT icd10_code)
FROM clinical.diagnoses

UNION ALL
SELECT 'diagnoses: rows whose code has 2+ different descriptions',
       count(*), (SELECT count(*) FROM clinical.diagnoses)
FROM clinical.diagnoses d
WHERE replace(d.icd10_code, '.', '') IN (
    SELECT replace(icd10_code, '.', '') FROM clinical.diagnoses
    GROUP BY 1 HAVING count(DISTINCT icd10_description) > 1)

UNION ALL
SELECT 'diagnoses: encounters with 2+ primary diagnoses',
       count(*) FILTER (WHERE primaries > 1), count(*)
FROM (SELECT encounter_id, count(*) FILTER (WHERE is_primary) AS primaries
      FROM clinical.diagnoses GROUP BY encounter_id) prim

UNION ALL
SELECT 'diagnoses: encounters with diagnoses but no primary',
       count(*) FILTER (WHERE primaries = 0), count(*)
FROM (SELECT encounter_id, count(*) FILTER (WHERE is_primary) AS primaries
      FROM clinical.diagnoses GROUP BY encounter_id) prim

UNION ALL
SELECT 'procedures: cpt_code not 5 digits',
       count(*) FILTER (WHERE cpt_code !~ '^[0-9]{5}$' OR cpt_code IS NULL), count(*)
FROM clinical.procedures

UNION ALL
SELECT 'procedures: rows whose cpt_code has 2+ different descriptions',
       count(*), (SELECT count(*) FROM clinical.procedures)
FROM clinical.procedures p
WHERE p.cpt_code IN (SELECT cpt_code FROM clinical.procedures
                     GROUP BY 1 HAVING count(DISTINCT cpt_description) > 1);
