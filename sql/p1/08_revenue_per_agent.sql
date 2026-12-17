-- Q8: What is the revenue per sales support agent, and how many customers does each one have?
-- Grain of the result: one row = one sales support agent, with revenue and number of customers

WITH customers AS (
    SELECT SupportRepId, COUNT(*) AS customers
    FROM raw.Customer
    GROUP BY SupportRepId
),
revenue AS (
    SELECT c.SupportRepId, SUM(i.Total) AS revenue
    FROM raw.Invoice i
    JOIN raw.Customer c ON c.CustomerId = i.CustomerId
    GROUP BY c.SupportRepId
)
SELECT e.FirstName || ' ' || e.LastName AS agent,
       ROUND(r.revenue, 2)              AS revenue,
       cu.customers
FROM raw.Employee e
JOIN customers cu ON cu.SupportRepId = e.EmployeeId
JOIN revenue   r  ON r.SupportRepId  = e.EmployeeId
ORDER BY revenue DESC, agent;

-- Check: the result of the main query must cover all customers (59)
-- and all revenue (2,328.60); if a join lost an agent, these sums would be lower
WITH customers AS (
    SELECT SupportRepId, COUNT(*) AS customers
    FROM raw.Customer
    GROUP BY SupportRepId
),
revenue AS (
    SELECT c.SupportRepId, SUM(i.Total) AS revenue
    FROM raw.Invoice i
    JOIN raw.Customer c ON c.CustomerId = i.CustomerId
    GROUP BY c.SupportRepId
),
result AS (
    SELECT e.FirstName || ' ' || e.LastName AS agent,
           r.revenue,
           cu.customers
    FROM raw.Employee e
    JOIN customers cu ON cu.SupportRepId = e.EmployeeId
    JOIN revenue   r  ON r.SupportRepId  = e.EmployeeId
)
SELECT SUM(customers)          AS total_customers,
       ROUND(SUM(revenue), 2)  AS total_revenue
FROM result;
