"""
Load the raw Frankfurter rate files into DuckDB table raw.rates, with Polars (lazy).

Usage:
    python scripts/load_rates_polars.py
    python scripts/load_rates_polars.py --raw-dir data/raw/rates --db data/rates_polars.duckdb

P2 stretch: the same load as load_rates.py, with the reading and the
transformation done in Polars. The result must be the same table: same
columns, same types, same rows (proof: EXCEPT in both directions, without
loaded_at, see scripts/compare_rates_loads.sql).

Decisions:
  1. Polars has no lazy reader for a JSON ARRAY ([{...}, {...}]). The scan_*
     functions cover CSV, Parquet, IPC, NDJSON (one object per line), Delta,
     Iceberg and a few more; for a JSON array there is only the eager
     pl.read_json. Options were:
       a. read each file eagerly, concat, then .lazy() for everything after;
       b. convert the arrays to NDJSON (a second copy of raw on disk, or the
          same eager read in memory) and scan_ndjson;
       c. make ingest write NDJSON (breaks ingest decision 9: raw is stored
          exactly as the source sent it, the tool downstream does not decide);
       d. scan_parquet on data/rates.parquet (fully lazy, but the load would
          read a derived file that can be stale, not raw).
     Chosen: a. Raw stays untouched, and the data is tiny (83 KB, 61 files),
     so the eager read costs nothing. The lazy part (cast, select, sort) is
     one plan that Polars optimizes and runs once, at .collect().
     The price, stated honestly: what lazy mode gains at READ time
     (projection and predicate pushdown into the reader: read only the
     needed columns and rows) does not happen here, because the files are
     already fully read. For large data the choice would be a derived
     Parquet layer read with scan_parquet, with raw JSON as the source.
  2. loaded_at is NOT made in Polars. DuckDB adds it in the same CREATE OR
     REPLACE TABLE ... AS SELECT that writes the Polars DataFrame, as
     current_timestamp, exactly like load_rates.py. Reasons: one clock and one
     definition for both versions (start of the DuckDB transaction), and the
     same type (TIMESTAMPTZ). datetime.now() in Python would be another clock
     and, without a time zone, another type, so the schemas would differ.
     Polars does what it is here for: reading and transforming.
  3. Transaction and checks are not copied: replace_and_check() and CHECKS
     come from load_rates.py. Two copies of the same rules drift apart.
     Also json_files() (only *.json, never *.tmp) and the default paths.
  4. Column types are given explicitly (RAW_SCHEMA), as in load_rates.py.
     date is read as a string and cast to Date in the lazy plan.
  5. DuckDB reads the Polars DataFrame directly in SQL: con.register() gives
     it a name for the CREATE statement. DuckDB keeps insertion order, so the
     sort done in Polars is the order of the table.
  6. DuckDB reads a Polars DataFrame through Arrow, and that needs the
     pyarrow package (without it: "No module named 'pyarrow'"). So pyarrow is
     a dependency of this script and is pinned in requirements.txt with polars.

.explain() of the lazy plan, run once (Polars 2.2.0, 61 files),
python scripts/load_rates_polars.py --explain:

    SORT BY [col("date"), col("source_file")]
       WITH_COLUMNS:
       [col("date").str.strptime(["raise"])]
        DF ["date", "base", "quote", "rate", ...]; PROJECT */5 COLUMNS

  Read bottom-up. The source is an in-memory DataFrame (DF), not a scan: that
  is decision 1, there is no reader to push anything into. Then the cast
  (strptime, "raise" = fail on a bad date), then the sort. The .select() from
  transform() is gone: the optimizer saw it keeps all 5 columns in the same
  order and folded it into "PROJECT */5 COLUMNS". That is what lazy gives:
  the plan is optimized as a whole before anything runs.
"""

from __future__ import annotations

import argparse
import logging
import sys
from pathlib import Path

import duckdb
import polars as pl

from load_rates import DEFAULT_DB, DEFAULT_RAW_DIR, json_files, replace_and_check

RAW_SCHEMA = {"date": pl.String, "base": pl.String, "quote": pl.String, "rate": pl.Float64}

CREATE_SQL = """
CREATE OR REPLACE TABLE raw.rates AS
SELECT *, current_timestamp AS loaded_at
FROM rates_df
"""

log = logging.getLogger("load_rates_polars")


def read_raw(files: list[Path]) -> pl.LazyFrame:
    """Eager read of every JSON array file (decision 1), then lazy."""
    frames = [
        pl.read_json(f, schema=RAW_SCHEMA).with_columns(source_file=pl.lit(f.name))
        for f in files
    ]
    return pl.concat(frames, how="vertical").lazy()


def transform(lf: pl.LazyFrame) -> pl.LazyFrame:
    """The lazy plan: cast, column order, sort. Nothing runs until .collect()."""
    return (
        lf.with_columns(pl.col("date").str.to_date("%Y-%m-%d"))
        .select("date", "base", "quote", "rate", "source_file")
        .sort("date", "source_file")
    )


def load(con: duckdb.DuckDBPyConnection, raw_dir: Path) -> tuple[int, int]:
    """Replace raw.rates from raw_dir/*.json via Polars. Returns (rows, distinct dates)."""
    files = json_files(raw_dir)
    if not files:
        raise ValueError(f"no *.json files in {raw_dir}")
    plan = transform(read_raw(files))
    log.debug("lazy plan:\n%s", plan.explain())
    rates_df = plan.collect()
    con.register("rates_df", rates_df)
    try:
        rows, dates = replace_and_check(con, CREATE_SQL, {}, len(files))
    finally:
        con.unregister("rates_df")
    log.info("raw.rates (polars): %d rows, %d distinct dates, from %d file(s)",
             rows, dates, len(files))
    return rows, dates


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[1])
    parser.add_argument("--raw-dir", type=Path, default=DEFAULT_RAW_DIR,
                        help=f"folder with YYYY-MM.json (default: {DEFAULT_RAW_DIR})")
    parser.add_argument("--db", type=Path, default=DEFAULT_DB,
                        help=f"DuckDB database file (default: {DEFAULT_DB})")
    parser.add_argument("--explain", action="store_true",
                        help="print the optimized lazy plan and exit")
    args = parser.parse_args(argv)

    logging.basicConfig(level=logging.INFO,
                        format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    if args.explain:
        print(transform(read_raw(json_files(args.raw_dir))).explain())
        return 0
    try:
        with duckdb.connect(str(args.db)) as con:
            load(con, args.raw_dir)
    except (ValueError, duckdb.Error, pl.exceptions.PolarsError) as exc:
        log.error("load failed, raw.rates unchanged: %s", exc)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
