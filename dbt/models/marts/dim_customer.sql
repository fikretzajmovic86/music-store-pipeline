-- Customer dimension, SCD type 2: one row per VERSION of a customer.
-- Built on the snapshot snap_customers (analytics_snapshots schema).
--
-- customer_key: surrogate key per version, from customer_id + dbt_valid_from.
-- customer_id alone repeats for every version of the same customer; the start
-- of the version makes it unique (a customer cannot have two versions that
-- start at the same moment).
--
-- valid_from / valid_to: the period in which this version was true.
-- The current version has no end in the snapshot (dbt_valid_to is NULL); here
-- it gets 9999-12-31, so a lookup "valid on date X" is a plain range
-- (valid_from <= X and X < valid_to) without a special case for NULL.
--
-- Limitation (docs/design.md): the snapshot started in December 2026, so every
-- first version is valid from then on. For invoices from 2009 to 2013 no
-- version was valid yet; "country at the time of sale" uses billing_country.

with snapshot as (
    select * from {{ ref('snap_customers') }}
)

select
    {{ dbt_utils.generate_surrogate_key(['customer_id', 'dbt_valid_from']) }} as customer_key,
    customer_id,
    first_name,
    last_name,
    company,
    address,
    city,
    state,
    country,
    postal_code,
    phone,
    fax,
    email,
    support_rep_id,
    cast(dbt_valid_from as timestamp)                                        as valid_from,
    cast(coalesce(dbt_valid_to, cast('9999-12-31' as timestamp)) as timestamp) as valid_to,
    dbt_valid_to is null                                                     as is_current
from snapshot
