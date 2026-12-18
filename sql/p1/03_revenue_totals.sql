-- Q3: Total revenue, number of invoices, average invoice value?
-- Grain of the result: one row = the whole store (total revenue, invoice count, average invoice)

SELECT ROUND(SUM(Total), 2) AS revenue,
       COUNT(*)             AS invoices,
       ROUND(AVG(Total), 2) AS avg_invoice
FROM raw.Invoice;

-- Check: revenue from invoice lines must equal revenue from invoices,
-- and every invoice key must be unique
SELECT ROUND(SUM(UnitPrice * Quantity), 2)                    AS revenue_from_lines,
       (SELECT COUNT(*) FROM raw.Invoice)                      AS invoices,
       (SELECT COUNT(DISTINCT InvoiceId) FROM raw.Invoice)     AS distinct_invoice_ids
FROM raw.InvoiceLine;
