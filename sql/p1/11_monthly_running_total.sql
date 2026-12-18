-- Q11: Show revenue per month with a running total.
-- Grain of the result: one row = one month, with its revenue and running total

WITH monthly AS (
    SELECT strftime(InvoiceDate, '%Y-%m')  AS month,
           SUM(Total::DECIMAL(10,2))       AS revenue
    FROM raw.Invoice
    GROUP BY month
)
SELECT month,
       revenue,
       SUM(revenue) OVER (ORDER BY month) AS running_total
FROM monthly
ORDER BY month;

-- Check: no month is missing, and the running total of the LAST month
-- must equal the total revenue from Q3 (2,328.60)
WITH monthly AS (
    SELECT strftime(InvoiceDate, '%Y-%m')  AS month,
           SUM(Total::DECIMAL(10,2))       AS revenue
    FROM raw.Invoice
    GROUP BY month
),
result AS (
    SELECT month, SUM(revenue) OVER (ORDER BY month) AS running_total
    FROM monthly
)
SELECT COUNT(*)                                              AS result_months,
       (SELECT date_diff('month', MIN(InvoiceDate), MAX(InvoiceDate)) + 1
        FROM raw.Invoice)                                    AS expected_months,
       arg_max(running_total, month)                         AS last_running_total,
       (SELECT SUM(Total::DECIMAL(10,2)) FROM raw.Invoice)   AS total_revenue
FROM result;
