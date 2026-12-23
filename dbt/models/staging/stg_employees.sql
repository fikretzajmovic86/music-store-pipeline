-- One row per employee. Source: raw.Employee.
-- reports_to is the employee_id of the manager (NULL for the general manager).
select
    cast(EmployeeId as integer)  as employee_id,
    FirstName                    as first_name,
    LastName                     as last_name,
    Title                        as title,
    cast(ReportsTo as integer)   as reports_to,
    cast(BirthDate as date)      as birth_date,
    cast(HireDate as date)       as hire_date,
    Address                      as address,
    City                         as city,
    State                        as state,
    Country                      as country,
    PostalCode                   as postal_code,
    Phone                        as phone,
    Fax                          as fax,
    Email                        as email
from {{ source('raw', 'Employee') }}
