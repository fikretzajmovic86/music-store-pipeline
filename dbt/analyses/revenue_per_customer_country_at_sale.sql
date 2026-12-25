-- Revenue per country of the customer VERSION valid on the invoice date
-- (point-in-time join through fct_invoice.customer_key).
--   dbt show --select revenue_per_customer_country_at_sale --limit 30
-- Compare with the current country (dim_customer on customer_id and is_current):
-- after the simulated second load customer 1 lives in Portugal today, but all
-- of their invoices are from 2009-2013, when the version said Brazil.
select
    c.country,
    count(*)            as invoices,
    sum(f.total_usd)    as revenue_usd
from {{ ref('fct_invoice') }} as f
join {{ ref('dim_customer') }} as c
    on c.customer_key = f.customer_key
group by c.country
order by revenue_usd desc, c.country
