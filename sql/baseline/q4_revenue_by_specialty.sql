WITH deduplicated_bills AS (
    SELECT DISTINCT ON (encounter_id, charge_amount, billed_at)
           encounter_id, charge_amount, paid_amount, billed_at
    FROM clinical.billing
    ORDER BY encounter_id, charge_amount, billed_at, billing_id
)
SELECT s.specialty_name,
       date_trunc('month', b.billed_at)::date AS month,
       sum(b.charge_amount)                   AS billed_amount,
       sum(b.paid_amount)                     AS paid_amount
FROM deduplicated_bills b
JOIN clinical.encounters e  ON e.encounter_id = b.encounter_id
JOIN clinical.specialties s ON s.specialty_id = e.specialty_id
GROUP BY s.specialty_name, date_trunc('month', b.billed_at)
ORDER BY s.specialty_name, month;
