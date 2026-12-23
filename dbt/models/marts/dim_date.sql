-- One row per calendar day, 2009-01-01 to 2013-12-31 (1,826 days).
--
-- Generated with dbt_utils.date_spine, NOT derived from the invoice dates:
-- a calendar derived from sales has no row for a day without sales, so a
-- report "revenue per day/month" would silently skip those days instead of
-- showing 0, and a day can never be "missing" from a generated calendar.
-- The range covers every invoice (2009-01-01 .. 2013-12-22) in whole years.
--
-- Portable SQL only (DuckDB now, Snowflake in P4): EXTRACT and dbt's
-- cross-database macros, no DuckDB-only functions such as dayofweek().

with days as (

    {{ dbt_utils.date_spine(
        datepart = "day",
        start_date = "cast('2009-01-01' as date)",
        end_date = "cast('2014-01-01' as date)"
    ) }}
    -- end_date is exclusive: the last day is 2013-12-31

),

calendar as (

    select cast(date_day as date) as date_day
    from days

)

select
    -- yyyymmdd as an integer, e.g. 20090101: readable and sorts like the date
    cast(extract(year from date_day) * 10000
         + extract(month from date_day) * 100
         + extract(day from date_day) as integer)            as date_key,
    date_day,
    cast(extract(year from date_day) as integer)             as year,
    cast(extract(quarter from date_day) as integer)          as quarter,
    cast(extract(month from date_day) as integer)            as month,
    cast({{ dbt.date_trunc('month', 'date_day') }} as date)  as month_start,
    -- ISO day of week, Monday = 1 .. Sunday = 7. Counted from a known Monday
    -- (2000-01-03) instead of a weekday function: those differ between
    -- warehouses (Sunday = 0 or 1, and Snowflake depends on WEEK_START).
    cast(mod({{ dbt.datediff("cast('2000-01-03' as date)", "date_day", "day") }}, 7) + 1
         as integer)                                         as day_of_week_iso,
    mod({{ dbt.datediff("cast('2000-01-03' as date)", "date_day", "day") }}, 7) >= 5
                                                             as is_weekend
from calendar
