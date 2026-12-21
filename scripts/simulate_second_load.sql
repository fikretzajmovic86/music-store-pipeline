-- simulate_second_load.sql
-- Pretends the source system sent a second export with two changed customers.
-- Run from the repo root:  duckdb data/music.duckdb < scripts/simulate_second_load.sql
--
-- Idempotent: every UPDATE sets fixed values, so a second run leaves raw.Customer
-- exactly as the first run did. The snapshot then sees no difference and adds no
-- version, so dim_customer stays at 61 rows.
--
-- Not protected against a reload: load_chinook.sql does CREATE OR REPLACE and brings
-- back the original customers. The next dbt build would see customer 1 "move back"
-- to Brazil and customer 2 get the old email back, and record both as new versions.

BEGIN TRANSACTION;

-- Customer 1 (Luís Gonçalves) moves from São José dos Campos, Brazil to Porto, Portugal.
UPDATE raw.Customer
SET Address    = 'Rua de Santa Catarina 112',
    City       = 'Porto',
    State      = NULL,
    Country    = 'Portugal',
    PostalCode = '4000-442'
WHERE CustomerId = 1;

-- Customer 2 (Leonie Köhler) gets a new email address.
UPDATE raw.Customer
SET Email = 'leonie.koehler@example.de'
WHERE CustomerId = 2;

COMMIT;

SELECT CustomerId, FirstName, LastName, City, Country, Email
FROM raw.Customer
WHERE CustomerId IN (1, 2)
ORDER BY CustomerId;
