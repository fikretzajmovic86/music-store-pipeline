-- Every employee has exactly one current version, and its versions do not
-- overlap: each version ends exactly where the next one starts (the same rule
-- as assert_dim_customer_one_current_version). Returns the employees that
-- break either rule.
with versions as (
    select
        employee_id,
        valid_to,
        is_current,
        lead(valid_from) over (partition by employee_id order by valid_from) as next_valid_from
    from {{ ref('dim_employee') }}
),

per_employee as (
    select
        employee_id,
        sum(case when is_current then 1 else 0 end)                      as current_versions,
        sum(case when next_valid_from is not null
                  and valid_to <> next_valid_from then 1 else 0 end)     as gaps_or_overlaps
    from versions
    group by employee_id
)

select *
from per_employee
where current_versions <> 1
   or gaps_or_overlaps > 0
