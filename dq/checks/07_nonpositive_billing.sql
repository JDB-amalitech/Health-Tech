-- DQ 07  Negative or zero billing, and amounts that contradict the status
-- Negative charges can be legitimate (refunds, adjustments): flag, never delete.
SELECT 'billing: charge_amount < 0 (refund / adjustment?)' AS check_item,
       count(*) FILTER (WHERE charge_amount < 0) AS affected_rows, count(*) AS base_rows
FROM clinical.billing

UNION ALL
SELECT 'billing: charge_amount = 0',
       count(*) FILTER (WHERE charge_amount = 0), count(*) FROM clinical.billing

UNION ALL
SELECT 'billing: charge_amount or paid_amount NULL',
       count(*) FILTER (WHERE charge_amount IS NULL OR paid_amount IS NULL), count(*) FROM clinical.billing

UNION ALL
SELECT 'billing: paid_amount < 0',
       count(*) FILTER (WHERE paid_amount < 0), count(*) FROM clinical.billing

UNION ALL
SELECT 'billing: paid_amount > charge_amount (overpaid)',
       count(*) FILTER (WHERE paid_amount > charge_amount), count(*) FROM clinical.billing

UNION ALL
SELECT 'billing: status ''paid'' but paid_amount < charge_amount',
       count(*) FILTER (WHERE payment_status = 'paid' AND paid_amount < charge_amount), count(*)
FROM clinical.billing

UNION ALL
SELECT 'billing: status ''outstanding'' but something was paid',
       count(*) FILTER (WHERE payment_status = 'outstanding' AND paid_amount > 0), count(*)
FROM clinical.billing

UNION ALL
SELECT 'billing: status ''partially_paid'' but paid 0 or in full',
       count(*) FILTER (WHERE payment_status = 'partially_paid'
                          AND (paid_amount = 0 OR paid_amount >= charge_amount)), count(*)
FROM clinical.billing

UNION ALL
SELECT 'billing: status contradicts the amounts (any of the three status checks)',
       count(*) FILTER (WHERE (payment_status = 'paid' AND paid_amount < charge_amount)
                           OR (payment_status = 'outstanding' AND paid_amount > 0)
                           OR (payment_status = 'partially_paid'
                               AND (paid_amount = 0 OR paid_amount >= charge_amount))), count(*)
FROM clinical.billing;
