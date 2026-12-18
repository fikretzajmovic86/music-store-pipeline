-- Stretch 1: In which months did revenue fall compared with the month before?
-- Grain of the result: one row = one month with lower revenue than the previous month
-- Note: LAG compares with the previous ROW, not the previous calendar month.
-- This is safe here because the Q11 check proves no month is missing
-- (60 months in the result = 60 months between the first and last invoice).

WITH monthly AS (
    SELECT strftime(InvoiceDate, '%Y-%m')  AS month,
           SUM(Total::DECIMAL(10,2))       AS revenue
    FROM raw.Invoice
    GROUP BY month
)
SELECT month,
       revenue,
       LAG(revenue) OVER (ORDER BY month)            AS previous_revenue,
       revenue - LAG(revenue) OVER (ORDER BY month)  AS change
FROM monthly
QUALIFY revenue < LAG(revenue) OVER (ORDER BY month)
ORDER BY month;

-- Check: months with a drop + months without a drop must be 59
-- (60 months minus the first, which has no previous month: LAG returns NULL)
WITH monthly AS (
    SELECT strftime(InvoiceDate, '%Y-%m')  AS month,
           SUM(Total::DECIMAL(10,2))       AS revenue
    FROM raw.Invoice
    GROUP BY month
),
compared AS (
    SELECT month, revenue, LAG(revenue) OVER (ORDER BY month) AS previous_revenue
    FROM monthly
)
SELECT COUNT(*) FILTER (WHERE revenue <  previous_revenue) AS months_with_drop,
       COUNT(*) FILTER (WHERE revenue >= previous_revenue) AS months_without_drop,
       COUNT(*) FILTER (WHERE previous_revenue IS NULL)    AS months_without_previous,
       COUNT(*)                                            AS all_months
FROM compared;
