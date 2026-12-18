-- Q12: Return only the latest invoice of each customer. Then write it a second way with QUALIFY.
-- Grain of the result: one row = one customer, with their latest invoice

-- Version A: ROW_NUMBER in a subquery
WITH ranked AS (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY CustomerId
                              ORDER BY InvoiceDate DESC, InvoiceId DESC) AS rn
    FROM raw.Invoice
)
SELECT InvoiceId, CustomerId, InvoiceDate, Total
FROM ranked
WHERE rn = 1
ORDER BY CustomerId;

-- Version B: QUALIFY
SELECT InvoiceId, CustomerId, InvoiceDate, Total
FROM raw.Invoice
QUALIFY ROW_NUMBER() OVER (PARTITION BY CustomerId
                           ORDER BY InvoiceDate DESC, InvoiceId DESC) = 1
ORDER BY CustomerId;

-- Check: both versions return the same rows (empty difference in BOTH directions),
-- and the result has exactly one row per customer with invoices (59)
WITH version_a AS (
    SELECT InvoiceId, CustomerId
    FROM (
        SELECT InvoiceId, CustomerId,
               ROW_NUMBER() OVER (PARTITION BY CustomerId
                                  ORDER BY InvoiceDate DESC, InvoiceId DESC) AS rn
        FROM raw.Invoice
    )
    WHERE rn = 1
),
version_b AS (
    SELECT InvoiceId, CustomerId
    FROM raw.Invoice
    QUALIFY ROW_NUMBER() OVER (PARTITION BY CustomerId
                               ORDER BY InvoiceDate DESC, InvoiceId DESC) = 1
),
differences AS (
    (SELECT * FROM version_a EXCEPT SELECT * FROM version_b)
    UNION ALL
    (SELECT * FROM version_b EXCEPT SELECT * FROM version_a)
)
SELECT (SELECT COUNT(*) FROM version_a)                      AS result_rows,
       (SELECT COUNT(DISTINCT CustomerId) FROM version_a)    AS result_customers,
       (SELECT COUNT(DISTINCT CustomerId) FROM raw.Invoice)  AS customers_with_invoices,
       (SELECT COUNT(*) FROM differences)                    AS rows_only_in_one_version;
