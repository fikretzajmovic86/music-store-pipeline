-- One row per invoice line (2,240): one track on one invoice. Answers revenue
-- per genre and per artist (join to dim_track).
--
-- Customer and invoice date are attributes of the INVOICE, not of the line, so
-- they come from stg_invoices. That join goes to the "one" side (a line has
-- exactly one invoice), so it cannot add rows; equal_rowcount against
-- stg_invoice_lines proves it. stg_invoices, not fct_invoice: the line fact
-- does not depend on the other fact, both are built from staging.
--
-- amount_usd = unit_price_usd * quantity. In DuckDB DECIMAL(10,2) * INTEGER
-- stays exact (a DECIMAL, unlike division), but widens to DECIMAL(18,2); the
-- CAST keeps it DECIMAL(10,2), the same type as total_usd in fct_invoice.
--
-- No EUR on the lines (design decision): lines converted and rounded one by
-- one do not add up to the invoice's EUR amount. EUR lives in fct_invoice.

with lines as (
    select * from {{ ref('stg_invoice_lines') }}
),

invoices as (
    select invoice_id, customer_id, invoice_date
    from {{ ref('stg_invoices') }}
)

select
    l.invoice_line_id,
    l.invoice_id,
    l.track_id,
    i.customer_id,
    i.invoice_date,
    l.quantity,
    l.unit_price_usd,
    cast(l.unit_price_usd * l.quantity as decimal(10, 2)) as amount_usd
from lines as l
left join invoices as i
    on l.invoice_id = i.invoice_id
