-- One row per calendar day of dim_date (1,826), with the EUR->USD rate that
-- applies on that day: the last ECB rate published ON OR BEFORE the day.
-- The ECB publishes no rate on weekends and holidays, so for those days the
-- rate comes from an earlier date (rate_date < date_day).
--
-- Trap: dim_date starts 2009-01-01, but the rate for that day was published on
-- 2008-12-31, a date that is NOT in the calendar. A "fill forward" over the
-- calendar (left join the rates to the days, then LAST_VALUE ... IGNORE NULLS)
-- only sees rates inside the calendar and would leave 2009-01-01 NULL. So the
-- days are joined to ALL published rates (stg_rates), not only to those
-- inside the calendar.
--
-- Pattern: candidates + ROW_NUMBER (same as P1 question 12), standard SQL that
-- also runs on Snowflake in P4. Not used on purpose:
--   * ASOF JOIN: DuckDB syntax; Snowflake's as-of join is written differently.
--   * QUALIFY: not available in every warehouse; WHERE rn = 1 works everywhere.
-- Cost: every (day, earlier rate) pair, about 1.2 million rows. Nothing at
-- this size. A "max 7 days back" bound would make it smaller, but it would
-- hide an assumption (a longer gap would drop the day silently).
--
-- Ties: stg_rates has one row per rate_date (tested unique), so ORDER BY
-- rate_date DESC picks exactly one row per day.

with calendar as (
    select date_day from {{ ref('dim_date') }}
),

rates as (
    select rate_date, usd_per_eur from {{ ref('stg_rates') }}
),

candidates as (
    select
        c.date_day,
        r.rate_date,
        r.usd_per_eur,
        row_number() over (
            partition by c.date_day
            order by r.rate_date desc
        ) as rn
    from calendar as c
    join rates as r
        on r.rate_date <= c.date_day      -- every rate on or before the day
)

select
    date_day,
    rate_date,
    usd_per_eur
from candidates
where rn = 1                              -- the latest of them
