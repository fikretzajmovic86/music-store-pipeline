-- Employee dimension, SCD type 2: one row per VERSION of an employee.
-- Built on the snapshot snap_employees; the same rules as dim_customer:
--
-- employee_key: hash of employee_id + dbt_valid_from (snapshot_valid_from),
-- the date the snapshot wrote and never changes. Not from valid_from, which is
-- changed for first versions: a key built from it would change with the rule.
--
-- valid_from: 1900-01-01 for the first version of every employee, an
-- ASSUMPTION (docs/design.md, "Point-in-time join"): we only know the employee
-- from the first snapshot on. Later versions keep the snapshot's date (a change
-- we saw is a fact). is_valid_from_assumed marks the assumption.
--
-- valid_to: 9999-12-31 for the current version, so "valid on date X" is the
-- half-open range valid_from <= X and X < valid_to.
with snapshot as (
    select
        *,
        row_number() over (partition by employee_id order by dbt_valid_from) as version_number
    from {{ ref('snap_employees') }}
)

select
    {{ dbt_utils.generate_surrogate_key(['employee_id', 'dbt_valid_from']) }} as employee_key,
    employee_id,
    first_name,
    last_name,
    first_name || ' ' || last_name                                           as full_name,
    title,
    reports_to,
    birth_date,
    hire_date,
    address,
    city,
    state,
    country,
    postal_code,
    phone,
    fax,
    email,
    version_number,
    case
        when version_number = 1 then cast('1900-01-01' as timestamp)
        else cast(dbt_valid_from as timestamp)
    end                                                                      as valid_from,
    version_number = 1                                                       as is_valid_from_assumed,
    cast(dbt_valid_from as timestamp)                                        as snapshot_valid_from,
    cast(coalesce(dbt_valid_to, cast('9999-12-31' as timestamp)) as timestamp) as valid_to,
    dbt_valid_to is null                                                     as is_current
from snapshot
