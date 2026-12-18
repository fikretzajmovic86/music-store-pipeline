-- Q1: How many rows does each table have?
-- Grain of the result: one row = one table in raw, with its row count

SELECT 'Album' AS table_name, COUNT(*) AS row_count FROM raw.Album
UNION ALL
SELECT 'Artist' AS table_name, COUNT(*) AS row_count FROM raw.Artist
UNION ALL
SELECT 'Customer' AS table_name, COUNT(*) AS row_count FROM raw.Customer
UNION ALL
SELECT 'Employee' AS table_name, COUNT(*) AS row_count FROM raw.Employee
UNION ALL
SELECT 'Genre' AS table_name, COUNT(*) AS row_count FROM raw.Genre
UNION ALL
SELECT 'Invoice' AS table_name, COUNT(*) AS row_count FROM raw.Invoice
UNION ALL
SELECT 'InvoiceLine' AS table_name, COUNT(*) AS row_count FROM raw.InvoiceLine
UNION ALL
SELECT 'MediaType' AS table_name, COUNT(*) AS row_count FROM raw.MediaType
UNION ALL
SELECT 'Track' AS table_name, COUNT(*) AS row_count FROM raw.Track
ORDER BY table_name;

