-- One row per invoice line (one track on one invoice). Source: raw.InvoiceLine.
-- Money: DECIMAL(10,2). The line amount (unit_price * quantity) is computed in
-- the fact, not here: staging only renames and casts.
select
    cast(InvoiceLineId as integer)     as invoice_line_id,
    cast(InvoiceId as integer)         as invoice_id,
    cast(TrackId as integer)           as track_id,
    cast(UnitPrice as decimal(10, 2))  as unit_price_usd,
    cast(Quantity as integer)          as quantity
from {{ source('raw', 'InvoiceLine') }}
