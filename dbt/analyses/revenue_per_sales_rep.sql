-- Invoices and revenue per sales rep, as at the sale (point-in-time through
-- the customer version and the employee version).
--   dbt show --select revenue_per_sales_rep
select
    e.full_name         as sales_rep,
    e.title,
    count(*)            as invoices,
    sum(f.total_usd)    as revenue_usd
from {{ ref('fct_invoice') }} as f
join {{ ref('dim_employee') }} as e
    on e.employee_key = f.sales_rep_employee_key
group by e.full_name, e.title
order by revenue_usd desc
