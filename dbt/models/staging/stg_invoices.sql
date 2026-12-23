-- One row per invoice. Source: raw.Invoice.
-- invoice_date: TIMESTAMP -> DATE. Every InvoiceDate is at 00:00:00, so no
--   information is lost (checked in the design: no time of day in the data).
-- Money: DECIMAL(10,2), totals are USD with 2 decimals (max 25.86).
select
    cast(InvoiceId as integer)      as invoice_id,
    cast(CustomerId as integer)     as customer_id,
    cast(InvoiceDate as date)       as invoice_date,
    BillingAddress                  as billing_address,
    BillingCity                     as billing_city,
    BillingState                    as billing_state,
    BillingCountry                  as billing_country,
    BillingPostalCode               as billing_postal_code,
    cast(Total as decimal(10, 2))   as total_usd
from {{ source('raw', 'Invoice') }}
