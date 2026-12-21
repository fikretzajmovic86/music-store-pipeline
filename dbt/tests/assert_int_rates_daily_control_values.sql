-- Control values from the design (docs/design.md):
--   2009-01-01 (New Year)  -> rate of 2008-12-31, 1.3917 (outside the calendar!)
--   2013-12-22 (Sunday)    -> rate of Friday 2013-12-20, 1.3655
-- Returns a row for every control value that does not match.
with expected as (
    select cast('2009-01-01' as date) as date_day,
           cast('2008-12-31' as date) as rate_date,
           cast(1.3917 as decimal(10, 4)) as usd_per_eur
    union all
    select cast('2013-12-22' as date),
           cast('2013-12-20' as date),
           cast(1.3655 as decimal(10, 4))
)

select e.*, r.rate_date as actual_rate_date, r.usd_per_eur as actual_usd_per_eur
from expected as e
left join {{ ref('int_rates_daily') }} as r
    on e.date_day = r.date_day
where r.date_day is null
   or r.rate_date <> e.rate_date
   or r.usd_per_eur <> e.usd_per_eur
