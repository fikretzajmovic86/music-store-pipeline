-- The sales rep on every invoice is the rep of the customer version valid on
-- the invoice date, and the employee version is valid on that date too.
-- relationships only checks that the key exists; this checks the path:
--   invoice -> customer version (valid at sale) -> support_rep_id
--           -> employee version (valid at sale)
-- Returns the invoices that break it.
select
    f.invoice_id,
    f.invoice_date,
    c.support_rep_id,
    e.employee_id,
    e.valid_from,
    e.valid_to
from {{ ref('fct_invoice') }} as f
join {{ ref('dim_customer') }} as c
    on c.customer_key = f.customer_key
join {{ ref('dim_employee') }} as e
    on e.employee_key = f.sales_rep_employee_key
where e.employee_id <> c.support_rep_id
   or f.sales_rep_employee_id <> c.support_rep_id
   or not (e.valid_from <= cast(f.invoice_date as timestamp)
           and cast(f.invoice_date as timestamp) < e.valid_to)
