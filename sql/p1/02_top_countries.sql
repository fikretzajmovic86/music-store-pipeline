-- Q2: Which five countries have the most customers?
-- Grain of the result: one row = one country, with its number of customers (top 5)

SELECT Country, COUNT(*) AS customers
FROM raw.Customer
GROUP BY Country
ORDER BY customers DESC, Country
LIMIT 5;

-- Check: the sum of customers over all countries (no LIMIT) must equal
-- the row count of raw.Customer from Q1 (59)

SELECT SUM(customers) AS total_customers
FROM (
    SELECT Country, COUNT(*) AS customers
    FROM raw.Customer
    GROUP BY Country
);
