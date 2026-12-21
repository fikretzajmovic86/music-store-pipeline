-- stg_rates casts rate to DECIMAL(10,4). This test fails if any raw rate has
-- more than 4 decimals, so the cast can never round a rate silently.
select date, rate
from {{ source('raw', 'rates') }}
where rate <> round(rate, 4)
