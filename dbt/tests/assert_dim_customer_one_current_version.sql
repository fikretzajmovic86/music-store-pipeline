-- Every customer has exactly one current version, and its versions do not
-- overlap: each version ends exactly where the next one starts.
-- Returns the customers that break either rule.
with versions as (
    select
        customer_id,
        valid_from,
        valid_to,
        is_current,
        lead(valid_from) over (partition by customer_id order by valid_from) as next_valid_from
    from {{ ref('dim_customer') }}
),

per_customer as (
    select
        customer_id,
        sum(case when is_current then 1 else 0 end)                      as current_versions,
        sum(case when next_valid_from is not null
                  and valid_to <> next_valid_from then 1 else 0 end)     as gaps_or_overlaps
    from versions
    group by customer_id
)

select *
from per_customer
where current_versions <> 1
   or gaps_or_overlaps > 0
