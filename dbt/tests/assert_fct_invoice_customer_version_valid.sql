-- Every invoice points to a version of ITS OWN customer that was valid on the
-- invoice date (point-in-time join, half-open interval). relationships only
-- checks that customer_key exists somewhere in dim_customer; this checks it is
-- the right customer and the right period. Returns the invoices that break it.
select
    f.invoice_id,
    f.customer_id,
    f.invoice_date,
    c.customer_id as version_customer_id,
    c.valid_from,
    c.valid_to
from {{ ref('fct_invoice') }} as f
join {{ ref('dim_customer') }} as c
    on c.customer_key = f.customer_key
where c.customer_id <> f.customer_id
   or not (c.valid_from <= cast(f.invoice_date as timestamp)
           and cast(f.invoice_date as timestamp) < c.valid_to)
