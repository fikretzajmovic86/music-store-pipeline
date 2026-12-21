"""Tests for scripts/load_rates_polars.py: it must build the same table as load_rates.py."""

import json
from pathlib import Path

import duckdb
import polars as pl

import load_rates as lr
import load_rates_polars as lp


def rec(day, rate, quote="USD"):
    return {"date": day, "base": "EUR", "quote": quote, "rate": rate}


def write_month(raw_dir, name, records):
    raw_dir.mkdir(parents=True, exist_ok=True)
    (raw_dir / name).write_text(json.dumps(records))


def sample_raw(tmp_path):
    """Two months that share a date (2008-12-31), like the real API answers."""
    raw = tmp_path / "raw"
    write_month(raw, "2008-12.json", [rec("2008-12-30", 1.40), rec("2008-12-31", 1.3917)])
    write_month(raw, "2009-01.json", [rec("2008-12-31", 1.3917), rec("2009-01-02", 1.3866)])
    (raw / "2009-02.json.tmp").write_text('[{"date": "broken')   # must be ignored
    return raw


def rows(db):
    with duckdb.connect(str(db)) as con:
        return con.execute(
            "SELECT * EXCLUDE (loaded_at) FROM raw.rates ORDER BY ALL").fetchall()


def schema(db):
    with duckdb.connect(str(db)) as con:
        return con.execute(
            "SELECT column_name, data_type FROM duckdb_columns() "
            "WHERE schema_name = 'raw' AND table_name = 'rates' "
            "ORDER BY column_index").fetchall()


def test_read_and_transform_are_lazy(tmp_path):
    plan = lp.transform(lp.read_raw(lr.json_files(sample_raw(tmp_path))))
    assert isinstance(plan, pl.LazyFrame)
    assert "SORT BY" in plan.explain()


def test_same_table_as_duckdb_load(tmp_path):
    raw = sample_raw(tmp_path)
    a, b = tmp_path / "duckdb.duckdb", tmp_path / "polars.duckdb"
    assert lr.main(["--raw-dir", str(raw), "--db", str(a)]) == 0
    assert lp.main(["--raw-dir", str(raw), "--db", str(b)]) == 0
    assert rows(b) == rows(a)                  # same rows, duplicates included
    assert len(rows(b)) == 4
    assert schema(b) == schema(a)              # same columns and types, loaded_at too
    assert ("loaded_at", "TIMESTAMP WITH TIME ZONE") in schema(b)


def test_shared_check_rolls_back(tmp_path):
    raw, db = sample_raw(tmp_path), tmp_path / "polars.duckdb"
    assert lp.main(["--raw-dir", str(raw), "--db", str(db)]) == 0
    before = rows(db)
    write_month(raw, "2009-02.json", [rec("2009-02-02", 0.88, quote="GBP")])
    assert lp.main(["--raw-dir", str(raw), "--db", str(db)]) == 1
    assert rows(db) == before                  # "only EUR -> USD" from load_rates.CHECKS


def test_no_files_is_an_error(tmp_path):
    (tmp_path / "raw").mkdir()
    assert lp.main(["--raw-dir", str(tmp_path / "raw"),
                    "--db", str(tmp_path / "t.duckdb")]) == 1
