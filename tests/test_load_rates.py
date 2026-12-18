"""Tests for scripts/load_rates.py. Each test uses its own DuckDB file in tmp_path."""

import json
import shutil
from pathlib import Path

import duckdb
import pytest

import load_rates as lr

FIXTURE = Path(__file__).parent / "fixtures" / "rates_2009-01.json"


def write_month(raw_dir, name, records):
    raw_dir.mkdir(parents=True, exist_ok=True)
    (raw_dir / name).write_text(json.dumps(records))


def rec(day, rate, base="EUR", quote="USD"):
    return {"date": day, "base": base, "quote": quote, "rate": rate}


def table(db):
    """The data columns only: loaded_at is metadata and changes on every run."""
    with duckdb.connect(str(db)) as con:
        return con.execute(
            "SELECT * EXCLUDE (loaded_at) FROM raw.rates ORDER BY ALL").fetchall()


def loaded_at(db):
    with duckdb.connect(str(db)) as con:
        return con.execute("SELECT DISTINCT loaded_at FROM raw.rates").fetchall()


def test_json_files_skips_tmp_and_other_files(tmp_path):
    for name in ["2009-02.json", "2009-01.json", "2009-03.json.tmp", "notes.txt"]:
        (tmp_path / name).write_text("[]")
    assert [p.name for p in lr.json_files(tmp_path)] == ["2009-01.json", "2009-02.json"]


def test_load_saved_response(tmp_path):
    raw, db = tmp_path / "raw", tmp_path / "t.duckdb"
    raw.mkdir()
    shutil.copy(FIXTURE, raw / "2009-01.json")
    expected = len(json.loads(FIXTURE.read_text()))
    assert lr.main(["--raw-dir", str(raw), "--db", str(db)]) == 0
    rows = table(db)
    assert len(rows) == expected
    assert {r[4] for r in rows} == {"2009-01.json"}     # source_file, name only


def test_duplicate_dates_are_kept(tmp_path):
    raw, db = tmp_path / "raw", tmp_path / "t.duckdb"
    write_month(raw, "2008-12.json", [rec("2008-12-30", 1.40), rec("2008-12-31", 1.3917)])
    write_month(raw, "2009-01.json", [rec("2008-12-31", 1.3917), rec("2009-01-02", 1.3866)])
    with duckdb.connect(str(db)) as con:
        assert lr.load(con, raw) == (4, 3)           # 4 rows, 3 distinct dates


def test_second_run_gives_the_same_data(tmp_path):
    raw, db = tmp_path / "raw", tmp_path / "t.duckdb"
    write_month(raw, "2009-01.json", [rec("2009-01-02", 1.3866)])
    (raw / "2009-02.json.tmp").write_text('[{"date": "broken')   # crash leftover
    assert lr.main(["--raw-dir", str(raw), "--db", str(db)]) == 0
    first, first_loaded = table(db), loaded_at(db)
    assert lr.main(["--raw-dir", str(raw), "--db", str(db)]) == 0
    assert table(db) == first                  # data: identical
    assert len(first) == 1
    assert len(loaded_at(db)) == 1             # metadata: one value per run
    assert loaded_at(db) != first_loaded       # ... and a new one each run


def test_all_rows_of_one_run_share_loaded_at(tmp_path):
    raw, db = tmp_path / "raw", tmp_path / "t.duckdb"
    write_month(raw, "2009-01.json", [rec("2009-01-02", 1.3866), rec("2009-01-05", 1.3582)])
    write_month(raw, "2009-02.json", [rec("2009-02-02", 1.28)])
    lr.main(["--raw-dir", str(raw), "--db", str(db)])
    assert len(loaded_at(db)) == 1


def test_reingested_month_replaces_its_old_rows(tmp_path):
    raw, db = tmp_path / "raw", tmp_path / "t.duckdb"
    write_month(raw, "2009-01.json", [rec("2009-01-02", 1.0)])
    lr.main(["--raw-dir", str(raw), "--db", str(db)])
    write_month(raw, "2009-01.json", [rec("2009-01-02", 1.3866)])
    lr.main(["--raw-dir", str(raw), "--db", str(db)])
    assert [r[3] for r in table(db)] == [1.3866]


def test_failed_check_rolls_back_and_keeps_old_table(tmp_path):
    raw, db = tmp_path / "raw", tmp_path / "t.duckdb"
    write_month(raw, "2009-01.json", [rec("2009-01-02", 1.3866)])
    lr.main(["--raw-dir", str(raw), "--db", str(db)])
    before = table(db)
    write_month(raw, "2009-02.json", [rec("2009-02-02", 0.8, quote="GBP")])
    assert lr.main(["--raw-dir", str(raw), "--db", str(db)]) == 1
    assert table(db) == before


def test_no_files_is_an_error(tmp_path):
    (tmp_path / "raw").mkdir()
    with duckdb.connect(str(tmp_path / "t.duckdb")) as con:
        with pytest.raises(ValueError, match="no \\*.json files"):
            lr.load(con, tmp_path / "raw")
