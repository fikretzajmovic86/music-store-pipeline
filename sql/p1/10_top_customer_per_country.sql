-- Q10: For each country, who is the top customer by revenue?
-- Grain of the result: one row = one country, with its top customer by revenue

-- Tie decision: ROW_NUMBER returns exactly one customer per country (24 rows,
-- as the plan expects). When customers have the same revenue, the one with the
-- lowest CustomerId wins. This happens in the United Kingdom, where all three
-- customers have 37.62. RANK() would return all tied customers instead, but then
-- the result is no longer one row per country (26 rows).

WITH customer_revenue AS (
    SELECT c.Country,
           c.CustomerId,
           c.FirstName || ' ' || c.LastName AS customer,
            SUM(i.Total::DECIMAL(10,2))      AS revenue
    FROM raw.Customer c
    JOIN raw.Invoice i ON i.CustomerId = c.CustomerId
    GROUP BY c.Country, c.CustomerId, customer
),
ranked AS (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY Country
                              ORDER BY revenue DESC, CustomerId) AS rn
    FROM customer_revenue
)
SELECT Country, customer, ROUND(revenue, 2) AS revenue
FROM ranked
WHERE rn = 1
ORDER BY Country;

-- Check: the result must have exactly one row per country that has customers (24)
WITH customer_revenue AS (
    SELECT c.Country, c.CustomerId, SUM(i.Total::DECIMAL(10,2)) AS revenue
    FROM raw.Customer c
    JOIN raw.Invoice i ON i.CustomerId = c.CustomerId
    GROUP BY c.Country, c.CustomerId
),
result AS (
    SELECT *
    FROM customer_revenue
    QUALIFY ROW_NUMBER() OVER (PARTITION BY Country
                               ORDER BY revenue DESC, CustomerId) = 1
)
SELECT COUNT(*)                                        AS result_rows,
       COUNT(DISTINCT Country)                         AS result_countries,
       (SELECT COUNT(DISTINCT Country) FROM raw.Customer) AS all_countries
FROM result;

-- Check: all customers in the United Kingdom by revenue (shows the tie)
SELECT c.CustomerId,
       c.FirstName || ' ' || c.LastName AS customer,
       SUM(i.Total::DECIMAL(10,2))      AS revenue,
       COUNT(*)                         AS invoices
FROM raw.Customer c
JOIN raw.Invoice i ON i.CustomerId = c.CustomerId
WHERE c.Country = 'United Kingdom'
GROUP BY c.CustomerId, customer
ORDER BY revenue DESC, c.CustomerId;
