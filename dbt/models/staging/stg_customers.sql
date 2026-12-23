-- One row per customer. Source: raw.Customer.
-- support_rep_id is the employee_id of the customer's support rep.
select
    cast(CustomerId as integer)   as customer_id,
    FirstName                     as first_name,
    LastName                      as last_name,
    Company                       as company,
    Address                       as address,
    City                          as city,
    State                         as state,
    Country                       as country,
    PostalCode                    as postal_code,
    Phone                         as phone,
    Fax                           as fax,
    Email                         as email,
    cast(SupportRepId as integer) as support_rep_id
from {{ source('raw', 'Customer') }}
