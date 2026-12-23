-- Step 15, reconciliation: raw -> staging -> marts must not lose or add money.
--   SUM(raw.Invoice.Total) = SUM(fct_invoice.total_usd) = SUM(fct_invoice_line.amount_usd)
-- Raw is the point: comparing only the two facts would not notice money lost
-- (or added) in staging, because both facts are built from staging.
--
-- Types: raw Total is DOUBLE, the facts are DECIMAL(10,2). The raw sum is
-- rounded to 2 decimals and CAST to DECIMAL(10,2), so the comparison is exact
-- (DECIMAL = DECIMAL) instead of DOUBLE vs DECIMAL with a float tail like
-- 2328.6000000000004.
--
-- Each table is summed on its own grain, then the three sums are compared:
-- never joined first, which would fan out. Returns a row if they differ.
with raw_total as (
    select cast(round(sum(Total), 2) as decimal(10, 2)) as usd
    from {{ source('raw', 'Invoice') }}
),

invoice_total as (
    select sum(total_usd) as usd from {{ ref('fct_invoice') }}
),

line_total as (
    select sum(amount_usd) as usd from {{ ref('fct_invoice_line') }}
)

select r.usd as raw_usd, i.usd as invoices_usd, l.usd as lines_usd
from raw_total as r
cross join invoice_total as i
cross join line_total as l
where r.usd <> i.usd
   or r.usd <> l.usd
