-- P2 stretch: convert the raw rate files into one Parquet file.
-- Run from the repo root:  duckdb -f scripts/rates_to_parquet.sql
-- Input:  data/raw/rates/*.json (only *.json, never *.tmp, same rule as load_rates.py)
-- Output: data/rates.parquet (derived from raw, can be rebuilt any time, not in Git)
-- Rerunnable: COPY ... TO overwrites the output file.

COPY (
    SELECT
        date,
        base,
        quote,
        rate,
        parse_filename(filename) AS source_file
    FROM read_json(
        'data/raw/rates/*.json',
        format = 'array',
        columns = {'date': 'DATE', 'base': 'VARCHAR', 'quote': 'VARCHAR', 'rate': 'DOUBLE'},
        filename = true
    )
    ORDER BY date, source_file
) TO 'data/rates.parquet' (FORMAT parquet);

-- Check: same rows as raw.rates (expect 1327 rows, 1303 distinct dates, 61 files)
SELECT COUNT(*) AS rows, COUNT(DISTINCT date) AS dates, COUNT(DISTINCT source_file) AS files
FROM 'data/rates.parquet';
