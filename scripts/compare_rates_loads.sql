-- P2 stretch: prove that load_rates.py and load_rates_polars.py give the same table.
-- Run from the repo root, after both loads:
--   python scripts/load_rates.py
--   python scripts/load_rates_polars.py --db data/rates_polars.duckdb
--   duckdb data/music.duckdb -f scripts/compare_rates_loads.sql
-- Expect: both EXCEPT counts 0, the same row counts, and the same schema.
-- loaded_at is left out: it is metadata and differs by design between runs.

ATTACH 'data/rates_polars.duckdb' AS pl (READ_ONLY);

-- 1. Rows: EXCEPT ALL in both directions (ALL also counts duplicates)
SELECT 'only in duckdb load' AS side, COUNT(*) AS rows FROM (
    SELECT * EXCLUDE (loaded_at) FROM raw.rates
    EXCEPT ALL
    SELECT * EXCLUDE (loaded_at) FROM pl.raw.rates
)
UNION ALL
SELECT 'only in polars load', COUNT(*) FROM (
    SELECT * EXCLUDE (loaded_at) FROM pl.raw.rates
    EXCEPT ALL
    SELECT * EXCLUDE (loaded_at) FROM raw.rates
)
UNION ALL
SELECT 'rows duckdb load', COUNT(*) FROM raw.rates
UNION ALL
SELECT 'rows polars load', COUNT(*) FROM pl.raw.rates;

-- 2. Schema: column names and types, including loaded_at (expect 0 rows)
(SELECT column_name, data_type FROM duckdb_columns()
 WHERE database_name = current_database() AND schema_name = 'raw' AND table_name = 'rates'
 EXCEPT
 SELECT column_name, data_type FROM duckdb_columns()
 WHERE database_name = 'pl' AND schema_name = 'raw' AND table_name = 'rates')
UNION ALL
(SELECT column_name, data_type FROM duckdb_columns()
 WHERE database_name = 'pl' AND schema_name = 'raw' AND table_name = 'rates'
 EXCEPT
 SELECT column_name, data_type FROM duckdb_columns()
 WHERE database_name = current_database() AND schema_name = 'raw' AND table_name = 'rates');
