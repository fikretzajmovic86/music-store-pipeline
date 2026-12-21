-- A date that appears in two raw rate files must have the same rate in both.
-- stg_rates keeps one of the rows; this test makes sure the choice cannot
-- change the result. Returns the offending dates (a passing test returns 0 rows).
select
    date,
    count(*)             as copies,
    count(distinct rate) as different_rates
from {{ source('raw', 'rates') }}
group by date
having count(distinct rate) > 1
