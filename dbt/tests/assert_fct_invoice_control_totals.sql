-- Control numbers from the plan's expected results for fct_invoice:
--   412 invoices, 2,328.60 USD, 1,733.53 EUR (each invoice rounded to cents,
--   then summed), 122 invoices whose rate_date is not the invoice date
--   (weekends and ECB holidays). Returns a row if any of them differs.
--
-- The numbers are hard-coded on purpose. They are an external reference (the
-- plan's expected results), not something derived from our own data: a test
-- that computed them from the model would only compare the model with itself.
-- If the source data ever changes legitimately, these numbers must be updated
-- by hand, and the failing test is the reminder to do it.
select
    count(*)                                                    as invoices,
    sum(total_usd)                                              as total_usd,
    sum(total_eur)                                              as total_eur,
    sum(case when rate_date <> invoice_date then 1 else 0 end)  as invoices_with_earlier_rate
from {{ ref('fct_invoice') }}
having count(*) <> 412
    or sum(total_usd) <> 2328.60
    or sum(total_eur) <> 1733.53
    or sum(case when rate_date <> invoice_date then 1 else 0 end) <> 122
