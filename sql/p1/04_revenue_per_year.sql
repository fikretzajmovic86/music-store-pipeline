-- Q4: What is the revenue per year?
-- Grain of the result: one row = one year, with its revenue

SELECT YEAR(InvoiceDate)    AS invoice_year,
       ROUND(SUM(Total), 2) AS revenue
FROM raw.Invoice
GROUP BY invoice_year
ORDER BY invoice_year;

-- Check: the yearly revenues must add up to the total revenue from Q3 (2,328.60)
SELECT ROUND(SUM(revenue), 2) AS total_revenue
FROM (
    SELECT YEAR(InvoiceDate) AS invoice_year, SUM(Total) AS revenue
    FROM raw.Invoice
    GROUP BY invoice_year
);
