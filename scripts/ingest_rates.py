"""
Ingest ECB EUR->USD reference rates from the Frankfurter API, one file per month.

Usage:
    python scripts/ingest_rates.py 2008-12 2013-12
    python scripts/ingest_rates.py 2008-12 2009-02 --raw-dir /some/other/folder

Each month is one request. The response body is written UNCHANGED, byte for
byte, to <raw-dir>/YYYY-MM.json. Running the script twice gives the same files.

Pure functions (no network, no clock; tested without the API):
  parse_month(value) -> date          "2009-01" -> date(2009, 1, 1)
  month_range(first, last) -> list    first day of every month, both ends included
  month_bounds(month) -> (date, date) first and last day of the month (API from/to)
  month_file(raw_dir, month) -> Path  raw_dir / "YYYY-MM.json"
  retry_wait(status, retry_after, attempt) -> float   seconds to wait before a retry
  should_retry(status, attempt) -> bool
  validate_response(body) -> int      number of records; raises ValueError if bad

Functions with side effects:
  fetch_month(session, month, sleep) -> bytes GET with retries, returns response.content
  write_atomic(path, body)                    temp file, fsync, then rename
  main(argv) -> int                           exit code: 0 ok, 1 at least one month failed

Decisions:
  1. Network errors are temporary, like 5xx, and are retried with the same
     rules as 5xx (status is None for them). "Network error" means
     requests.Timeout, requests.ConnectionError and
     requests.exceptions.ChunkedEncodingError (the connection broke in the
     middle of the body). ChunkedEncodingError is NOT a subclass of the other
     two, so it is listed on its own.
     Every other requests.RequestException (the common parent of all requests
     errors, e.g. InvalidURL, TooManyRedirects) is not temporary: that month
     fails at once, without retries. No requests error may crash the whole run.
  2. Waiting:
     - 429: the Retry-After header if it is a whole number of seconds; if it is
       missing or not a number (it may be an HTTP date), wait DEFAULT_WAIT_S and
       log a WARNING. We do not parse dates: that needs the current time, and
       Frankfurter sends seconds.
     - 5xx and network errors: exponential backoff, 2, 4, 8, 16 seconds.
     - Every wait is capped at MAX_WAIT_S.
     - Other 4xx (400, 404...) are not retried: the request itself is wrong.
  3. A 200 response is checked before writing: it must be valid JSON, a list,
     every item must have "date" and "rate", and it must not be empty. Every
     month has ECB working days, so 0 records means something is wrong: the
     month fails. Only after the check is the ORIGINAL body written.
  4. One failed month does not stop the run. The script goes on with the next
     month, logs a summary of failed months at the end, and returns exit code 1.
     Reason: a full run takes about 8 minutes because of the rate limit; one bad
     month should not waste the others. The script is idempotent, so a rerun for
     only the failed months fixes it.
  5. The default raw folder is resolved from the script's location
     (<repo>/data/raw/rates), so the script works from any working directory,
     for example when Airflow starts it. --raw-dir overrides it.
     write_atomic creates the folder if it does not exist.
  6. A crash between writing the temp file and renaming it leaves
     YYYY-MM.json.tmp. The final file is never half-written. load_rates.py must
     read only *.json files, never *.tmp.
  7. first month after last month is a user error (arguments swapped): the
     script stops with a clear message instead of doing nothing.
  8. No datetime.now(): the period comes only from the arguments.
  9. The raw file holds response.content (bytes), not response.text (str).
     response.text is requests' decoding of the bytes with a charset it picks
     (from the header, or guessed); writing it means encoding it again. For
     this ASCII JSON the result is the same, but the raw layer's rule is
     "store what the source sent", so we skip the decode/encode round trip.
     Note: response.content is the body after HTTP decompression (gzip), i.e.
     the JSON document itself, not the compressed bytes on the wire.
     json.loads accepts bytes, so validation reads the same bytes we write.
"""

from __future__ import annotations

import argparse
import json
import logging
import os
import sys
import time
from datetime import date, datetime, timedelta
from pathlib import Path

import requests

API_URL = "https://api.frankfurter.dev/v2/rates"
BASE = "EUR"
QUOTE = "USD"
PROVIDER = "ECB"
DEFAULT_RAW_DIR = Path(__file__).resolve().parent.parent / "data" / "raw" / "rates"
TIMEOUT_S = 30
MAX_ATTEMPTS = 5
DEFAULT_WAIT_S = 60
MAX_WAIT_S = 120

# Temporary network errors, retried like 5xx (decision 1).
TRANSIENT_ERRORS = (
    requests.Timeout,
    requests.ConnectionError,
    requests.exceptions.ChunkedEncodingError,
)

log = logging.getLogger("ingest_rates")


# ---------- pure functions ----------

def parse_month(value: str) -> date:
    """'2009-01' -> date(2009, 1, 1). Raises ValueError on a bad format."""
    return datetime.strptime(value, "%Y-%m").date()


def month_range(first: date, last: date) -> list[date]:
    """First day of every month from first to last, both included."""
    months = []
    current = first.replace(day=1)
    end = last.replace(day=1)
    while current <= end:
        months.append(current)
        current = (current + timedelta(days=32)).replace(day=1)
    return months


def month_bounds(month: date) -> tuple[date, date]:
    """First and last day of the month."""
    first = month.replace(day=1)
    next_month = (first + timedelta(days=32)).replace(day=1)
    return first, next_month - timedelta(days=1)


def month_file(raw_dir: Path, month: date) -> Path:
    return raw_dir / f"{month:%Y-%m}.json"


def should_retry(status: int | None, attempt: int) -> bool:
    """status None means a network error. attempt counts from 1."""
    if attempt >= MAX_ATTEMPTS:
        return False
    return status is None or status == 429 or 500 <= status <= 599


def retry_wait(status: int | None, retry_after: str | None, attempt: int) -> float:
    """Seconds to wait before the next attempt (see decision 2)."""
    if status == 429:
        if retry_after is not None and retry_after.strip().isdigit():
            wait = float(retry_after.strip())
        else:
            log.warning("429 without a usable Retry-After (%r), waiting %s s",
                        retry_after, DEFAULT_WAIT_S)
            wait = float(DEFAULT_WAIT_S)
    else:
        wait = float(2 ** attempt)
    return min(wait, float(MAX_WAIT_S))


def validate_response(body: bytes | str) -> int:
    """Number of records. Raises ValueError if the body is not what we expect."""
    try:
        data = json.loads(body)
    except (json.JSONDecodeError, UnicodeDecodeError) as exc:
        raise ValueError(f"response is not valid JSON: {exc}") from exc
    if not isinstance(data, list):
        raise ValueError(f"expected a JSON list, got {type(data).__name__}")
    if not data:
        raise ValueError("response has 0 records")
    for i, item in enumerate(data):
        if not isinstance(item, dict) or "date" not in item or "rate" not in item:
            raise ValueError(f"record {i} has no 'date' or 'rate': {item!r}")
    return len(data)


# ---------- side effects ----------

def fetch_month(session: requests.Session, month: date, sleep=time.sleep) -> bytes:
    """One month from the API, with retries. Returns the body bytes unchanged."""
    first, last = month_bounds(month)
    params = {"from": first.isoformat(), "to": last.isoformat(),
              "base": BASE, "quotes": QUOTE, "providers": PROVIDER}
    attempt = 0
    while True:
        attempt += 1
        status, retry_after, error = None, None, None
        try:
            response = session.get(API_URL, params=params, timeout=TIMEOUT_S)
            status = response.status_code
            if status == 200:
                return response.content
            retry_after = response.headers.get("Retry-After")
            error = f"HTTP {status}"
        except TRANSIENT_ERRORS as exc:
            error = f"network error: {exc.__class__.__name__}"
        except requests.RequestException as exc:
            raise RuntimeError(f"{month:%Y-%m}: request failed, not retried: "
                               f"{exc.__class__.__name__}: {exc}") from exc

        if not should_retry(status, attempt):
            raise RuntimeError(f"{month:%Y-%m}: giving up after {attempt} "
                               f"attempt(s), last error: {error}")
        wait = retry_wait(status, retry_after, attempt)
        log.info("%s: %s, retry %d/%d in %.0f s",
                 f"{month:%Y-%m}", error, attempt, MAX_ATTEMPTS - 1, wait)
        sleep(wait)


def write_atomic(path: Path, body: bytes) -> None:
    """Write bytes to a temp file in the SAME folder, fsync, then rename.

    fsync: the bytes are on disk before the rename, so after a power loss the
    final name never points to an empty or partial file.
    Same folder: os.replace is an atomic rename only within one file system.
    """
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    with open(tmp, "wb") as f:
        f.write(body)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)


def main(argv: list[str] | None = None, session: requests.Session | None = None,
         sleep=time.sleep) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[1])
    parser.add_argument("first_month", type=parse_month, help="YYYY-MM, e.g. 2008-12")
    parser.add_argument("last_month", type=parse_month, help="YYYY-MM, e.g. 2013-12")
    parser.add_argument("--raw-dir", type=Path, default=DEFAULT_RAW_DIR,
                        help=f"output folder (default: {DEFAULT_RAW_DIR})")
    args = parser.parse_args(argv)
    if args.first_month > args.last_month:
        parser.error(f"first month {args.first_month:%Y-%m} is after "
                     f"last month {args.last_month:%Y-%m}")

    logging.basicConfig(level=logging.INFO,
                        format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    session = session or requests.Session()
    months = month_range(args.first_month, args.last_month)
    log.info("ingesting %d month(s) into %s", len(months), args.raw_dir)

    failed = []
    for month in months:
        try:
            body = fetch_month(session, month, sleep=sleep)
            records = validate_response(body)
            path = month_file(args.raw_dir, month)
            write_atomic(path, body)
            log.info("%s: %d records -> %s", f"{month:%Y-%m}", records, path.name)
        except (RuntimeError, ValueError) as exc:
            log.error("%s: failed: %s", f"{month:%Y-%m}", exc)
            failed.append(f"{month:%Y-%m}")

    if failed:
        log.error("%d of %d month(s) failed: %s", len(failed), len(months),
                  ", ".join(failed))
        return 1
    log.info("done: %d month(s) written", len(months))
    return 0


if __name__ == "__main__":
    sys.exit(main())
