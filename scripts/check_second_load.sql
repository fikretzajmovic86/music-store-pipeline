-- check_second_load.sql
-- Checks after the second load (simulate_second_load.sql + dbt build).
-- Run from the repo root:  duckdb data/music.duckdb < scripts/check_second_load.sql

-- 1. dim_customer: expected 61 rows, 59 current, 59 distinct customers.
SELECT COUNT(*)                                     AS row_count,
       SUM(CASE WHEN is_current THEN 1 ELSE 0 END)  AS current_rows,
       COUNT(DISTINCT customer_id)                  AS distinct_customers
FROM analytics.dim_customer;

-- 2. Customer 1: expected two versions, Brazil closed, Portugal current.
SELECT customer_id, city, country, valid_from, valid_to, is_current
FROM analytics.dim_customer
WHERE customer_id = 1
ORDER BY valid_from;

-- 3. The fan-out trap. Joining on customer_id alone matches every version of a
--    customer, so the invoices of customers 1 and 2 are counted twice.
--    Expected: wrong 426 rows / 2405.84, right 412 rows / 2328.60.
SELECT 'customer_id only (wrong)' AS join_type,
       COUNT(*)                   AS invoice_rows,
       SUM(f.total_usd)           AS total_usd
FROM analytics.fct_invoice AS f
JOIN analytics.dim_customer AS c
  ON c.customer_id = f.customer_id
UNION ALL
SELECT 'customer_id + is_current (right)',
       COUNT(*),
       SUM(f.total_usd)
FROM analytics.fct_invoice AS f
JOIN analytics.dim_customer AS c
  ON c.customer_id = f.customer_id
 AND c.is_current;

-- 4. Revenue by the customer's CURRENT country, Brazil and Portugal, both joins side by side.
--    Expected (right): Brazil 28 / 150.48, Portugal 21 / 116.86.
--    The wrong join also counts customer 1 under Brazil (old version): Brazil 35 / 190.10,
--    Portugal 21 / 116.86, so Brazil looks as if nobody had left.
SELECT 'customer_id + is_current (right)' AS join_type,
       c.country,
       COUNT(*)          AS invoices,
       SUM(f.total_usd)  AS revenue_usd
FROM analytics.fct_invoice AS f
JOIN analytics.dim_customer AS c
  ON c.customer_id = f.customer_id
 AND c.is_current
WHERE c.country IN ('Brazil', 'Portugal')
GROUP BY c.country
UNION ALL
SELECT 'customer_id only (wrong)',
       c.country,
       COUNT(*),
       SUM(f.total_usd)
FROM analytics.fct_invoice AS f
JOIN analytics.dim_customer AS c
  ON c.customer_id = f.customer_id
WHERE c.country IN ('Brazil', 'Portugal')
GROUP BY c.country
ORDER BY join_type, country;
