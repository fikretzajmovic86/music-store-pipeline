-- Every invoice total must equal the sum of its lines (unit price x quantity),
-- and every invoice must have at least one line. Returns the invoices that
-- do not add up. Guards the "aggregate first, then join" pattern.
with lines as (
    select
        invoice_id,
        sum(unit_price_usd * quantity) as lines_usd
    from {{ ref('stg_invoice_lines') }}
    group by invoice_id
)

select f.invoice_id, f.total_usd, l.lines_usd, f.line_count
from {{ ref('fct_invoice') }} as f
left join lines as l
    on f.invoice_id = l.invoice_id
where l.lines_usd is null
   or l.lines_usd <> f.total_usd
   or f.line_count = 0
