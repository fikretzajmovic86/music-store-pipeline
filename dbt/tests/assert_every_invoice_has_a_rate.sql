-- Step 16: no invoice without an exchange rate.
--
-- What this adds to not_null on fct_invoice.usd_per_eur:
--   * not_null only looks at rows that ARE in fct_invoice. An invoice missing
--     from fct_invoice entirely (e.g. a join turned into an inner join, or a
--     filter) has no row, so no NULL, and not_null passes. This test starts
--     from the source of truth, stg_invoices, so a missing invoice is caught.
--   * When it fails, it says WHICH invoice, on WHICH date, and WHY: not_null
--     only reports a count ("FAIL 3"). With `dbt test --store-failures` or by
--     running the compiled SQL, the rows below are the diagnosis.
-- Returns one row per invoice that has no usable rate.

with invoices as (
    select invoice_id, invoice_date
    from {{ ref('stg_invoices') }}
),

facts as (
    select invoice_id, usd_per_eur, rate_date
    from {{ ref('fct_invoice') }}
)

select
    i.invoice_id,
    i.invoice_date,
    case
        when f.invoice_id is null  then 'invoice missing from fct_invoice'
        when f.usd_per_eur is null then 'no rate on or before the invoice date'
        when f.rate_date is null   then 'rate without rate_date'
    end as problem
from invoices as i
left join facts as f
    on i.invoice_id = f.invoice_id
where f.invoice_id is null
   or f.usd_per_eur is null
   or f.rate_date is null
