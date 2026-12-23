-- One row per invoice (412). Answers: revenue per month in USD and EUR,
-- average invoice value per country, revenue per country at the time of sale.
--
-- Line counts: the lines are aggregated to one row per invoice FIRST, and only
-- then joined to the invoice (P1 question 8 pattern). Joining the lines
-- directly would repeat every invoice once per line, and total_usd would fan
-- out (P1: 20,848.62 instead of 2,328.60).
--
-- EUR: total_eur = total_usd / usd_per_eur, rounded to cents PER INVOICE, then
-- summed in reports (design decision: an invoice states money in cents).
-- The rate is the one from int_rates_daily for the invoice date: the last ECB
-- rate on or before that date; rate_date shows which date it came from.
--
-- Type trap: in DuckDB, DECIMAL / DECIMAL returns DOUBLE (and ROUND of a DOUBLE
-- stays DOUBLE), so without the outer CAST, total_eur would be a DOUBLE and
-- its sum would print as 1733.5300000000004. CAST(... AS DECIMAL(10,2)) puts
-- the money back into an exact type, the same rule as in staging.
--
-- Keys (actual state, differs from the first design): the facts carry the
-- natural keys customer_id and invoice_date, not customer_key and date_key.
--   * customer_key: dim_customer is SCD2, but its history starts in December
--     2026, so a point-in-time join (valid_from <= invoice_date and
--     invoice_date < valid_to) finds no version for 2009-2013 invoices.
--     Half-open, not BETWEEN: a closed version's valid_to equals the next
--     version's valid_from, so BETWEEN would match both on that instant.
--     customer_key comes with the "point-in-time join" stretch. Until then,
--     join dim_customer on customer_id AND is_current (on customer_id alone
--     it fans out).
--   * invoice_date joins dim_date on date_day; dim_date.date_key exists for
--     tools that want an integer key.
-- billing_country answers "country at the time of sale" (design).

with invoices as (
    select * from {{ ref('stg_invoices') }}
),

line_counts as (
    select
        invoice_id,
        count(*)                 as line_count,
        count(distinct track_id) as distinct_track_count
    from {{ ref('stg_invoice_lines') }}
    group by invoice_id
),

rates as (
    select date_day, rate_date, usd_per_eur
    from {{ ref('int_rates_daily') }}
)

select
    i.invoice_id,
    i.customer_id,
    i.invoice_date,
    i.billing_country,
    coalesce(l.line_count, 0)              as line_count,
    coalesce(l.distinct_track_count, 0)    as distinct_track_count,
    i.total_usd,
    r.usd_per_eur,
    r.rate_date,
    cast(round(i.total_usd / r.usd_per_eur, 2) as decimal(10, 2)) as total_eur
from invoices as i
left join line_counts as l
    on i.invoice_id = l.invoice_id
left join rates as r
    on i.invoice_date = r.date_day
