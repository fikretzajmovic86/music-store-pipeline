"""Tests for scripts/ingest_rates.py. No test calls the real API."""

import json
from datetime import date
from pathlib import Path

import pytest
import requests

import ingest_rates as ir

FIXTURE = Path(__file__).parent / "fixtures" / "rates_2009-01.json"


# ---------- list of months ----------

def test_month_range_includes_both_ends_and_crosses_a_year():
    assert ir.month_range(date(2008, 12, 1), date(2009, 2, 1)) == [
        date(2008, 12, 1), date(2009, 1, 1), date(2009, 2, 1)]


def test_month_range_full_period_has_61_months():
    assert len(ir.month_range(date(2008, 12, 1), date(2013, 12, 1))) == 61


def test_month_range_single_month():
    assert ir.month_range(date(2009, 1, 1), date(2009, 1, 1)) == [date(2009, 1, 1)]


@pytest.mark.parametrize("month, last_day", [
    (date(2009, 1, 1), date(2009, 1, 31)),
    (date(2009, 2, 1), date(2009, 2, 28)),
    (date(2012, 2, 1), date(2012, 2, 29)),   # leap year
    (date(2013, 12, 1), date(2013, 12, 31)),
])
def test_month_bounds(month, last_day):
    assert ir.month_bounds(month) == (month, last_day)


def test_parse_month_rejects_bad_format():
    with pytest.raises(ValueError):
        ir.parse_month("2009-13")


# ---------- file name ----------

def test_month_file_name():
    assert ir.month_file(Path("raw"), date(2009, 1, 1)) == Path("raw/2009-01.json")


# ---------- retry decision ----------

@pytest.mark.parametrize("status, attempt, expected", [
    (429, 1, True),
    (503, 1, True),
    (None, 1, True),     # network error
    (404, 1, False),     # our request is wrong, retrying does not help
    (400, 1, False),
    (429, ir.MAX_ATTEMPTS, False),   # out of attempts
])
def test_should_retry(status, attempt, expected):
    assert ir.should_retry(status, attempt) is expected


def test_retry_wait_uses_retry_after_seconds():
    assert ir.retry_wait(429, "7", 1) == 7


def test_retry_wait_falls_back_when_retry_after_is_a_date():
    assert ir.retry_wait(429, "Wed, 21 Oct 2015 07:28:00 GMT", 1) == ir.DEFAULT_WAIT_S


def test_retry_wait_backoff_for_server_errors_and_cap():
    assert [ir.retry_wait(503, None, a) for a in (1, 2, 3)] == [2, 4, 8]
    assert ir.retry_wait(429, "999", 1) == ir.MAX_WAIT_S


# ---------- saved response (fixture) ----------

def test_validate_response_on_saved_response():
    body = FIXTURE.read_bytes()
    assert ir.validate_response(body) == len(json.loads(body))


@pytest.mark.parametrize("bad", [b"not json", b'{"date": "2009-01-02"}', b"[]",
                                 b'[{"date": "x"}]', b"\xff\xfe\xfa",
                                 b'[{"date": "2009-01-02", "rate": 1.3866}]'])  # no base/quote
def test_validate_response_rejects_bad_bodies(bad):
    with pytest.raises(ValueError):
        ir.validate_response(bad)


def test_validate_response_rejects_another_currency():
    """GBP analysis: one GBP record among USD records must fail the whole month."""
    data = json.loads(FIXTURE.read_bytes())
    data.append({"date": data[0]["date"], "base": "EUR", "quote": "GBP", "rate": 0.9525})
    with pytest.raises(ValueError, match="EUR->GBP, expected EUR->USD"):
        ir.validate_response(json.dumps(data).encode())


def test_main_keeps_old_file_when_response_has_another_currency(tmp_path):
    good = FIXTURE.read_bytes()
    (tmp_path / "2009-01.json").write_bytes(good)
    data = json.loads(good)
    data.append({"date": data[0]["date"], "base": "EUR", "quote": "GBP", "rate": 0.9525})
    session = FakeSession([FakeResponse(200, json.dumps(data).encode())])
    rc = ir.main(["2009-01", "2009-01", "--raw-dir", str(tmp_path)],
                 session=session, sleep=lambda s: None)
    assert rc == 1
    assert (tmp_path / "2009-01.json").read_bytes() == good


# ---------- fetch with a fake session (no network, no real waiting) ----------

class FakeResponse:
    def __init__(self, status_code, content=b"", headers=None):
        self.status_code = status_code
        self.content = content
        self.headers = headers or {}


class FakeSession:
    def __init__(self, responses):
        self.responses = list(responses)
        self.calls = []

    def get(self, url, params, timeout):
        self.calls.append(params)
        item = self.responses.pop(0)
        if isinstance(item, Exception):
            raise item
        return item


def test_fetch_month_retries_and_returns_bytes_unchanged():
    body = FIXTURE.read_bytes()
    session = FakeSession([
        FakeResponse(429, headers={"Retry-After": "3"}),
        requests.Timeout(),
        requests.exceptions.ChunkedEncodingError(),   # connection broke mid-body
        FakeResponse(200, body),
    ])
    waits = []
    assert ir.fetch_month(session, date(2009, 1, 1), sleep=waits.append) == body
    assert waits == [3, 4, 8]
    assert session.calls[0]["from"] == "2009-01-01"
    assert session.calls[0]["to"] == "2009-01-31"


def test_fetch_month_gives_up_with_clear_error():
    session = FakeSession([FakeResponse(503)] * ir.MAX_ATTEMPTS)
    with pytest.raises(RuntimeError, match="2009-01: giving up after"):
        ir.fetch_month(session, date(2009, 1, 1), sleep=lambda s: None)


def test_fetch_month_does_not_retry_other_request_errors():
    session = FakeSession([requests.TooManyRedirects("loop")])
    with pytest.raises(RuntimeError, match="not retried: TooManyRedirects"):
        ir.fetch_month(session, date(2009, 1, 1), sleep=lambda s: None)
    assert len(session.calls) == 1


# ---------- writing and rerunning ----------

def test_write_atomic_replaces_file_and_leaves_no_tmp(tmp_path):
    path = tmp_path / "rates" / "2009-01.json"   # folder does not exist yet
    ir.write_atomic(path, b"first")
    ir.write_atomic(path, b"second")
    assert path.read_bytes() == b"second"
    assert sorted(p.name for p in path.parent.iterdir()) == ["2009-01.json"]


def test_main_twice_gives_the_same_files(tmp_path):
    body = FIXTURE.read_bytes()
    args = ["2009-01", "2009-02", "--raw-dir", str(tmp_path)]
    for _ in range(2):
        session = FakeSession([FakeResponse(200, body), FakeResponse(200, body)])
        assert ir.main(args, session=session, sleep=lambda s: None) == 0
    assert sorted(p.name for p in tmp_path.iterdir()) == ["2009-01.json", "2009-02.json"]
    assert (tmp_path / "2009-01.json").read_bytes() == body   # byte for byte


def test_main_returns_1_and_keeps_going_when_a_month_fails(tmp_path):
    body = FIXTURE.read_bytes()
    session = FakeSession([FakeResponse(404), FakeResponse(200, body)])
    rc = ir.main(["2009-01", "2009-02", "--raw-dir", str(tmp_path)],
                 session=session, sleep=lambda s: None)
    assert rc == 1
    assert [p.name for p in tmp_path.iterdir()] == ["2009-02.json"]


def test_main_survives_a_non_retryable_request_error(tmp_path):
    body = FIXTURE.read_bytes()
    session = FakeSession([requests.TooManyRedirects("loop"), FakeResponse(200, body)])
    rc = ir.main(["2009-01", "2009-02", "--raw-dir", str(tmp_path)],
                 session=session, sleep=lambda s: None)
    assert rc == 1
    assert [p.name for p in tmp_path.iterdir()] == ["2009-02.json"]


def test_main_rejects_swapped_months(tmp_path):
    with pytest.raises(SystemExit):
        ir.main(["2009-03", "2009-01", "--raw-dir", str(tmp_path)])


# ---------- watermark (--since-last), pure functions ----------

def m(text):
    return ir.parse_month(text)


def months(*texts):
    return [m(t) for t in texts]


def test_existing_months_reads_only_exact_names():
    names = ["2009-02.json", "2009-01.json", "2009-03.json.tmp", "notes.txt",
             "2009-13.json", "2009-1.json", "x2009-04.json"]
    assert ir.existing_months(names) == months("2009-01", "2009-02")


def test_months_to_fetch_normal_case_refetches_watermark():
    existing = ir.month_range(m("2008-12"), m("2013-11"))
    assert ir.months_to_fetch(existing, m("2013-12")) == (months("2013-11", "2013-12"), [])


def test_months_to_fetch_watermark_equals_last():
    existing = ir.month_range(m("2008-12"), m("2013-12"))
    assert ir.months_to_fetch(existing, m("2013-12")) == (months("2013-12"), [])


def test_months_to_fetch_watermark_after_last_is_nothing_to_do():
    existing = ir.month_range(m("2008-12"), m("2013-12"))
    assert ir.months_to_fetch(existing, m("2013-06")) == ([], [])


def test_months_to_fetch_fills_gap_sorted_without_duplicates():
    existing = [x for x in ir.month_range(m("2008-12"), m("2013-12")) if x != m("2011-06")]
    assert ir.months_to_fetch(existing, m("2013-12")) == (
        months("2011-06", "2013-12"), months("2011-06"))


def test_months_to_fetch_gap_after_last_is_not_fetched():
    existing = months("2013-01", "2013-03")          # gap 2013-02, watermark 2013-03
    assert ir.months_to_fetch(existing, m("2013-01")) == ([], [])


def test_months_to_fetch_needs_files():
    with pytest.raises(ValueError):
        ir.months_to_fetch([], m("2013-12"))


# ---------- watermark, with real folders and a fake session ----------

def test_months_in_dir_ignores_tmp(tmp_path):
    for name in ["2009-01.json", "2009-02.json.tmp"]:
        (tmp_path / name).write_bytes(b"[]")
    assert ir.months_in_dir(tmp_path) == months("2009-01")
    assert ir.months_in_dir(tmp_path / "missing") == []


def test_main_since_last_fetches_gap_and_watermark(tmp_path, caplog):
    body = FIXTURE.read_bytes()
    for name in ["2009-01.json", "2009-03.json"]:          # 2009-02 is a gap
        (tmp_path / name).write_bytes(body)
    session = FakeSession([FakeResponse(200, body)] * 3)
    rc = ir.main(["--since-last", "2009-04", "--raw-dir", str(tmp_path)],
                 session=session, sleep=lambda s: None)
    assert rc == 0
    assert [c["from"] for c in session.calls] == ["2009-02-01", "2009-03-01", "2009-04-01"]
    assert "2009-02: no raw file below the watermark" in caplog.text


def test_main_since_last_nothing_to_do_is_exit_0(tmp_path):
    (tmp_path / "2013-12.json").write_bytes(FIXTURE.read_bytes())
    session = FakeSession([])
    assert ir.main(["--since-last", "2013-06", "--raw-dir", str(tmp_path)],
                   session=session) == 0
    assert session.calls == []


@pytest.mark.parametrize("argv", [
    ["--since-last", "2013-12"],                       # no raw files
    ["2008-12", "--since-last", "2013-12"],            # both forms
    ["2008-12"],                                       # LAST missing
    [],                                                # nothing
])
def test_main_usage_errors_exit_2(tmp_path, argv):
    with pytest.raises(SystemExit) as exc:
        ir.main(argv + ["--raw-dir", str(tmp_path)], session=FakeSession([]))
    assert exc.value.code == 2
