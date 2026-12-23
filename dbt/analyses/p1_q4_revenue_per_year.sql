-- P1 question 4 again, over the marts: revenue per year.
-- Grain of the result: one row = one year.
--
-- Compared with P1 (sql/p1/04_revenue_per_year.sql): NOT shorter. It has one
-- join more (fct_invoice -> dim_date), where P1 used YEAR(InvoiceDate) on raw.
-- What it gains instead:
--   * year is a named calendar attribute, not a DuckDB function (YEAR() is not
--     portable SQL); the same join gives quarter, month, weekend for free;
--   * no ROUND(): total_usd is DECIMAL(10,2), so the sum is exact
--     (P1 summed DOUBLEs and had to round);
--   * money already in USD and EUR on the same row (question 1 needs EUR).
-- Expected: 2009: 449.46, 2010: 481.45, 2011: 469.58, 2012: 477.53, 2013: 450.58

select
    d.year,
    sum(f.total_usd) as revenue_usd
from {{ ref('fct_invoice') }} as f
join {{ ref('dim_date') }} as d
    on f.invoice_date = d.date_day
group by d.year
order by d.year
