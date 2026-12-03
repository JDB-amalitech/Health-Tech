-- DQ 08  Billing cardinality (rows per encounter)
-- Decides the revenue grain for Phase 3: if an encounter can have several
-- billing rows, revenue must be summed per encounter before joining to
-- anything else, or it multiplies.
WITH per_enc AS (
    SELECT e.encounter_id, count(b.billing_id) AS bills
    FROM clinical.encounters e
    LEFT JOIN clinical.billing b ON b.encounter_id = e.encounter_id
    GROUP BY e.encounter_id
)
SELECT 'encounters with 0 billing rows' AS check_item,
       count(*) FILTER (WHERE bills = 0) AS affected_rows, count(*) AS base_rows FROM per_enc
UNION ALL
SELECT 'encounters with exactly 1 billing row', count(*) FILTER (WHERE bills = 1), count(*) FROM per_enc
UNION ALL
SELECT 'encounters with 2+ billing rows',       count(*) FILTER (WHERE bills > 1), count(*) FROM per_enc
UNION ALL
SELECT 'billing rows that sit on an encounter with 2+ billing rows',
       coalesce(sum(bills) FILTER (WHERE bills > 1), 0), (SELECT count(*) FROM clinical.billing)
FROM per_enc
UNION ALL
SELECT 'encounters with 2+ billing rows that are NOT exact copies (genuine split bills)',
       count(*), (SELECT count(*) FROM per_enc WHERE bills > 1)
FROM (SELECT encounter_id FROM clinical.billing GROUP BY encounter_id
      HAVING count(*) > 1
         AND count(DISTINCT (charge_amount, payer_type, billed_at, paid_amount, payment_status)) > 1) s
UNION ALL
SELECT 'encounters with 0 diagnoses', count(*), (SELECT count(*) FROM clinical.encounters)
FROM clinical.encounters e
WHERE NOT EXISTS (SELECT 1 FROM clinical.diagnoses d WHERE d.encounter_id = e.encounter_id);
