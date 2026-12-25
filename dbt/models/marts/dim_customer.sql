-- Customer dimension, SCD type 2: one row per VERSION of a customer.
-- Built on the snapshot snap_customers (analytics_snapshots schema).
--
-- customer_key: surrogate key per version, from customer_id + dbt_valid_from,
-- the moment the SNAPSHOT saw the version (snapshot_valid_from). Not from
-- valid_from below: that one is changed for the first version (1900-01-01),
-- and a key built from a changed date changes whenever the rule changes. If
-- the assumption were ever moved (to 2000-01-01, or to a real start date from
-- a CRM), every first-version key would get a new hash, and every fact row
-- that stored the old key would point to nothing. dbt_valid_from never changes
-- once the snapshot wrote it, so the key stays stable and can always be traced
-- back to its snapshot row.
--
-- valid_from: the FIRST version of every customer is valid from 1900-01-01,
-- not from the moment the snapshot first ran (December 2026). This is an
-- ASSUMPTION, not a fact (docs/design.md, "Point-in-time join"): we do not
-- know what the customer looked like before the first snapshot, only that the
-- first version is the oldest one we have. Without it, a point-in-time join
-- finds no version at all for the 2009-2013 invoices. Later versions keep the
-- snapshot's dbt_valid_from: a change we saw happen is a fact.
-- is_valid_from_assumed marks the rows where the assumption is used.
--
-- valid_to: the end of the version. The current version has no end in the
-- snapshot (dbt_valid_to is NULL); here it gets 9999-12-31, so a lookup
-- "valid on date X" is a plain half-open range (valid_from <= X and X < valid_to)
-- without a special case for NULL. A closed version's valid_to equals the next
-- version's valid_from (tested: no gaps, no overlaps).

with snapshot as (
    select
        *,
        row_number() over (partition by customer_id order by dbt_valid_from) as version_number
    from {{ ref('snap_customers') }}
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
