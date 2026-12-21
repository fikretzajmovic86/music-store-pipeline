"""
Load the raw Frankfurter rate files into DuckDB table raw.rates.

Usage:
    python scripts/load_rates.py
    python scripts/load_rates.py --raw-dir data/raw/rates --db data/music.duckdb

Reads every <raw-dir>/*.json written by ingest_rates.py and replaces raw.rates
with their contents: one row per record in the files.

Decisions:
  1. Only *.json is read. A leftover YYYY-MM.json.tmp from a crash (ingest
     decision 6) does not match the pattern *.json, so it is never loaded.
  2. No deduplication. The raw layer keeps what the source sent. Two monthly
     files can hold the same date (the API returns the last earlier rate when
     the first day of a month has none), so raw.rates has more rows than
     distinct dates. Choosing one row per date is a staging decision (P3).
  3. Two metadata columns:
     - source_file: file name only (e.g. "2009-01.json"), so a duplicate date
       can be traced back to the files it came from. The name, not the full
       path, so the value is the same on every machine.
     - loaded_at: when this load ran (TIMESTAMPTZ). One value for all rows of
       one run: current_timestamp in DuckDB is the start of the transaction.
  4. Rerunnable: full refresh. CREATE OR REPLACE TABLE rebuilds raw.rates from
     ALL files every time, so a second run gives the same DATA, and a month
     that was re-ingested replaces its old rows instead of adding to them.
     The table is small (about 1,300 rows), so a full refresh is cheap and
     simpler than an incremental load (which would need a delete per file).
  5. Atomic: the replace and the checks run in one transaction. If a check
     fails, ROLLBACK keeps the previous raw.rates; readers never see an empty
     or half-loaded table.
  6. Column types are given explicitly instead of inferred, so the schema does
     not depend on what the files happen to contain. rate stays DOUBLE (a JSON
     number, as received); casting to DECIMAL is a staging decision.
  7. Idempotency is claimed for the data columns (date, base, quote, rate,
     source_file), not for the metadata. loaded_at changes on every run by
     design: it answers "when was this loaded?". Checks and tests compare the
     table without it: SELECT * EXCLUDE (loaded_at).
  8. Checks before COMMIT: at least one row, no NULL date/rate, only EUR->USD,
     and every file gave at least one row. Any failure: exit code 1.
"""

from __future__ import annotations

import argparse
import logging
import sys
from pathlib import Path

import duckdb

REPO = Path(__file__).resolve().parent.parent
DEFAULT_RAW_DIR = REPO / "data" / "raw" / "rates"
DEFAULT_DB = REPO / "data" / "music.duckdb"

COLUMNS = {"date": "DATE", "base": "VARCHAR", "quote": "VARCHAR", "rate": "DOUBLE"}

log = logging.getLogger("load_rates")


def json_files(raw_dir: Path) -> list[Path]:
    """The files that will be loaded: *.json only, sorted by name."""
    return sorted(raw_dir.glob("*.json"))


LOAD_SQL = """
CREATE OR REPLACE TABLE raw.rates AS
SELECT
    date,
    base,
    quote,
    rate,
    parse_filename(filename) AS source_file,
    current_timestamp AS loaded_at
FROM read_json(
    $files,
    format = 'array',
    columns = $columns,
    filename = true
)
ORDER BY date, source_file
"""

CHECKS = {
    "table has rows":
        "SELECT COUNT(*) > 0 FROM raw.rates",
    "no NULL date or rate":
        "SELECT COUNT(*) = 0 FROM raw.rates WHERE date IS NULL OR rate IS NULL",
    "only EUR -> USD":
        "SELECT COUNT(*) = 0 FROM raw.rates WHERE base <> 'EUR' OR quote <> 'USD'",
    "every file gave rows":
        "SELECT COUNT(DISTINCT source_file) = $n_files FROM raw.rates",
    "one loaded_at per run":
        "SELECT COUNT(DISTINCT loaded_at) = 1 AND COUNT(loaded_at) = COUNT(*) FROM raw.rates",
}


def replace_and_check(con: duckdb.DuckDBPyConnection, create_sql: str,
                      params: dict, n_files: int) -> tuple[int, int]:
    """Run create_sql (CREATE OR REPLACE TABLE raw.rates ...) and CHECKS in one
    transaction; ROLLBACK keeps the old table if anything fails.
    Shared by load_rates.py and load_rates_polars.py, so both loads have the
    same transaction and the same checks (one copy of the logic, not two).
    Returns (rows, distinct dates).
    """
    con.execute("BEGIN TRANSACTION")
    try:
        con.execute("CREATE SCHEMA IF NOT EXISTS raw")
        con.execute(create_sql, params)
        for name, sql in CHECKS.items():
            check_params = {"n_files": n_files} if "$n_files" in sql else {}
            ok = con.execute(sql, check_params).fetchone()[0]
            if not ok:
                raise ValueError(f"check failed: {name}")
        rows, dates = con.execute(
            "SELECT COUNT(*), COUNT(DISTINCT date) FROM raw.rates").fetchone()
        con.execute("COMMIT")
    except Exception:
        con.execute("ROLLBACK")
        raise
    return rows, dates


def load(con: duckdb.DuckDBPyConnection, raw_dir: Path) -> tuple[int, int]:
    """Replace raw.rates from raw_dir/*.json. Returns (rows, distinct dates)."""
    files = json_files(raw_dir)
    if not files:
        raise ValueError(f"no *.json files in {raw_dir}")
    rows, dates = replace_and_check(
        con, LOAD_SQL, {"files": [str(f) for f in files], "columns": COLUMNS}, len(files))
    log.info("raw.rates: %d rows, %d distinct dates, from %d file(s)",
             rows, dates, len(files))
    return rows, dates


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[1])
    parser.add_argument("--raw-dir", type=Path, default=DEFAULT_RAW_DIR,
                        help=f"folder with YYYY-MM.json (default: {DEFAULT_RAW_DIR})")
    parser.add_argument("--db", type=Path, default=DEFAULT_DB,
                        help=f"DuckDB database file (default: {DEFAULT_DB})")
    args = parser.parse_args(argv)

    logging.basicConfig(level=logging.INFO,
                        format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    try:
        with duckdb.connect(str(args.db)) as con:
            load(con, args.raw_dir)
    except (ValueError, duckdb.Error) as exc:
        log.error("load failed, raw.rates unchanged: %s", exc)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
