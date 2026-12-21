-- One row per published ECB rate date (expected: 1,303 rows from 1,327).
--
-- The only staging model that changes the number of rows. Why there are
-- duplicates: each monthly file is requested from the 1st of the month. When
-- the 1st has no ECB rate (weekend, holiday), the API adds the last earlier
-- rate, so e.g. 2008-12-31 is in 2008-12.json AND in 2009-01.json.
--
-- Which row is kept: the duplicated rows carry the same ECB rate (checked:
-- tests/assert_duplicate_rate_dates_agree.sql fails if they ever differ), so
-- any row gives the same result, but the choice must be deterministic. We keep
-- the row from the date's own month file, which is the alphabetically first
-- source_file among the duplicates (the extra copy is always in the NEXT
-- month's file). ORDER BY source_file is plain, portable SQL.
--
-- No filter on currency: base = EUR and quote = USD are tests on the source
-- (accepted_values), so a second currency fails loudly instead of being hidden.
--
-- rate: DECIMAL(10,4). ECB publishes EUR/USD with 4 decimals (1.3917);
-- tests/assert_rates_have_max_4_decimals.sql fails if a rate had more, so the
-- cast can never round silently.

with ranked as (
    select
        cast(date as date)                  as rate_date,
        base,
        quote,
        cast(rate as decimal(10, 4))        as usd_per_eur,
        source_file,
        loaded_at,
        row_number() over (
            partition by date
            order by source_file
        )                                   as rn
    from {{ source('raw', 'rates') }}
)

select
    rate_date,
    base,
    quote,
    usd_per_eur,
    source_file,
    loaded_at
from ranked
where rn = 1
