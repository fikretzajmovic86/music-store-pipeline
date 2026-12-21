-- dim_date must have exactly one row per day between its first and last day:
-- no gaps, no duplicates. Compared with the span of the calendar itself, so
-- the test stays valid if the range ever changes. (Today: 2009-01-01 to
-- 2013-12-31 = 1,826 days.) Returns a row (= fails) if the counts differ.
select
    count(*)                                                        as days,
    {{ dbt.datediff("min(date_day)", "max(date_day)", "day") }} + 1 as expected_days
from {{ ref('dim_date') }}
having count(*) <> {{ dbt.datediff("min(date_day)", "max(date_day)", "day") }} + 1
