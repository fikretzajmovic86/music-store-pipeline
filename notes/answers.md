# Answers

Written in my own words before reading Appendix B.

## P1: Ask the music store

### 1. What is the grain of Invoice, and what is the grain of InvoiceLine? What is the grain of your result in question 5?
- Invoice: one row is one invoice.
- InvoiceLine: one row is one track sold on one invoice. It is one sale of a track, not one track:
  the same track can be sold many times, so its TrackId appears in many rows.
- Result of question 5: one row is one artist, with that artist's revenue from invoice lines.

### 2. Why did the fan-out in the first "watch out" note not produce an error?
After joining Invoice to InvoiceLine, one row is one invoice line, so each
invoice's `Total` repeats once per line and `SUM(Total)` counts it several times.

There is no error because the query is valid SQL. The join does exactly what
it was asked to do: it returns one row for every matching pair of invoice and
invoice line. The database checks syntax and types, not meaning. It does not
know that `Total` belongs to the invoice grain and must not be summed at the
line grain. So the query runs and returns a wrong number (20,848.62 instead of
2,328.60) without any warning.

How to catch it: after every join, ask what one row now represents, and compare
`COUNT(*)` with `COUNT(DISTINCT InvoiceId)`. If the count grows after the join,
the grain changed. Then sum a measure that belongs to the new grain
(`UnitPrice * Quantity`), or sum `Total` before the join.
Reconcile the number with a second, independent calculation (`SUM(UnitPrice * Quantity)`
from InvoiceLine, or `SUM(Total)` from Invoice without a join). In a pipeline these checks
become tests that fail the run.

### 3. What is the difference between WHERE and HAVING, and between WHERE and QUALIFY?
**WHERE vs HAVING.** `WHERE` filters rows before grouping. `HAVING` filters groups after
grouping, so it can use aggregates like `COUNT(*)` or `SUM(...)`.

Example with Q2 (customers per country):
- Only customers whose company is filled in: a condition on single rows, so
  `WHERE Company IS NOT NULL`, before `GROUP BY`.
- Only countries with at least 5 customers: a condition on the group's count,
  so `HAVING COUNT(*) >= 5`. This returns USA, Canada, Brazil and France.
`WHERE COUNT(*) >= 5` is an error, because the count does not exist yet when
WHERE runs.

**WHERE vs QUALIFY**
`WHERE` filters single rows before grouping and before window functions are
computed. `QUALIFY` filters rows after window functions are computed, so it can
use their results.

The order in which a query is evaluated:
FROM/JOIN → WHERE → GROUP BY → HAVING → window functions → QUALIFY → ORDER BY → LIMIT

`WHERE ROW_NUMBER() OVER (...) = 1` does not work because when WHERE runs, the
row numbers do not exist yet: ROW_NUMBER needs to see all rows of the partition,
and WHERE is still deciding which rows those are. DuckDB rejects it with an
error. `QUALIFY` runs after the window functions, so the row number is already
there and can be filtered.

Without QUALIFY (standard SQL), you compute the window function in a subquery
or CTE and filter with `WHERE rn = 1` in the outer query, as in Q12 version A.
QUALIFY is a shorter way to write the same thing, as in Q12 version B. It is
supported by DuckDB and Snowflake, but not by every database.

Summary: WHERE filters rows, HAVING filters groups, QUALIFY filters the results
of window functions.

### 4. A track's artist is found through its album. When would that give the wrong artist?
In Chinook an album has one `ArtistId`, and a track has no artist of its own.
So every track gets the album's artist. That is wrong when one album has tracks
by different artists: compilations, soundtracks, live albums with guests, or
tracks featuring another artist. Chinook shows this with the artist "Various
Artists": 4 albums (e.g. "Carnaval 2001") with 56 tracks, whose revenue goes to
"Various Artists" instead of the real performers. Covers are a related case:
the album artist is the performer, while the `Composer` column on Track may name
someone else.

## Notes from working on P1

### LEFT JOIN with a filter in WHERE (question 7)
`WHERE` runs after the join. The LEFT JOIN keeps every track; for tracks with no sale, all
InvoiceLine columns are NULL. `WHERE il.InvoiceLineId IS NULL` keeps exactly those rows, so it
works. A filter such as `il.UnitPrice > 1` would drop the NULL rows, because a comparison with
NULL is never true, and the LEFT JOIN would act like an inner join. InvoiceLineId is the primary
key, so it is never NULL in a real row: NULL there can only mean "no match".

## P2: Daily rates ingestion

### 1. What does idempotent mean, and how did you make this script idempotent?
Idempotent means that one run or ten runs with the same input give the same end state. A rerun
after a failure repairs the result instead of doubling it: no duplicate rows, no half-written files.

Ingest (`ingest_rates.py`):
- The period comes only from the arguments, never from `datetime.now()`, so every run sends the
  same requests.
- One file per month with a fixed name, `YYYY-MM.json`. A rerun replaces the file, never appends.
- The bytes are written exactly as received, so the same response gives a byte-identical file.
- Atomic write (temp file, `fsync`, `os.replace`): after a crash there is either the old complete
  file or the new complete file, never half of one. A leftover `.tmp` is ignored by the load.
- One failed month does not stop the run; a rerun of only that month repairs it.

Load (`load_rates.py`):
- Full refresh with `CREATE OR REPLACE TABLE` from all `*.json`. Nothing is added to existing rows,
  so a rerun cannot double them. Only `*.json` is read, never `*.tmp`.
- The replace and the checks run in one transaction; if a check fails, `ROLLBACK` keeps the old table.
- Deterministic content: explicit column types, the file name instead of the full path, a fixed
  `ORDER BY`.
- `loaded_at` is metadata and changes on purpose. Idempotency is claimed for the data columns;
  tests compare the table without `loaded_at`.

Proof: a second full run gave 61 files with the same checksums and again 1,327 rows.

Limitation: the scripts are idempotent only while the source is stable. If the ECB corrected an old
rate, a rerun would write the new value. That is what we want, but "the same result" assumes the
same source data.

### 2. Why does the raw layer keep the duplicate dates?
When a month starts on a weekend or holiday, the API also returns the last rate before it, so
that date is in two month files (2008-12-31 is in the December and the January file). This is
not an error. The raw layer keeps the data exactly as it arrived; the duplicates are removed in
one place later, in `stg_rates` (1,327 raw rows, 1,303 distinct dates).

### 3. Invoices start on 1 January 2009. Why does the range start in December 2008?
1 January 2009 is a holiday with no ECB rate. Invoice 1 needs the last published rate on or
before its date, which is 2008-12-31 (1.3917). Without December 2008 that rate would be missing.

### 4. What would change if the API offered only "latest rates" and no history?
- Invoices from 2009: there would be no rate for them at all, because today's answer says nothing
  about 2009. We would need another historical source (e.g. the ECB's history file), or the
  amounts would stay in USD with a note.
- Raw files: every run records one day that can never be requested again. The raw folder is no
  longer a copy we can rebuild, but a history only we have. Files would be named by the rate date
  in the response, not by the run date, and never overwritten or deleted. A lost file is a day lost
  for good, so backups become important.
- Reruns: a run tomorrow cannot reproduce today. A rerun on the same day is still safe (same rate
  date), and a weekend run returns Friday's rate, which naming by rate date handles. But a missed
  day cannot be fetched later and stays a gap.
- Operations: the script would have to run every business day on a schedule (the orchestrator in
  P6), with an alert when a run is missing, because a missed run cannot be repaired later.

### 5. Which parts of your script are tested, which are not, and why?
Tested (40 tests, none goes to the network): the pure logic (months, month bounds, file names,
arguments), the retry and wait decisions, validation on a real saved response and on bad responses,
`fetch_month` with a fake session (429, Timeout, ChunkedEncodingError, giving up, an error that is
not retried), writing (replace, no `.tmp` left, two runs give the same bytes, a failed month gives
exit code 1, swapped months are rejected) and the load (only `*.json`, duplicates kept, same data on
a second run, rollback, empty folder, one `loaded_at` per run).

Not tested:
- The real API: tests must be fast and repeatable, and the API is slow, rate-limited and can change.
  The contract was checked by hand (curl) and by two full runs. If Frankfurter changed its format,
  the tests would still pass; only `validate_response` would catch it at run time.
- The real behaviour of `requests`: the fake session raises what I tell it to. That a broken
  chunked response really raises `ChunkedEncodingError` was checked once by hand, not in tests.
  The timeout is not tested, and the second run showed exactly that gap: a request hung for
  7 minutes with a 30 s timeout.
- Crash safety: `fsync` matters only on power loss or an OS crash, which a unit test cannot cause.
  A crash between writing the temp file and the rename is not simulated (it could be, by making
  `os.replace` raise in a test). It is argued in the docstring, not proven.
- Real waiting: `sleep` is injected, so real waits were only seen in the log.
- Log messages (e.g. the WARNING for an unusable Retry-After) are not checked.
- The load of the real 61 files was checked by hand in checkpoint 2, not by a test.
- A locked database (the DuckDB CLI open on the same file).

Why: the unit tests cover the decisions that are mine (retries, validation, file handling, load
rules). The parts that belong to other systems (API, network, disk) were checked with real runs or
are only argued.

## P2 stretch

### Raw JSON to one Parquet file (`scripts/rates_to_parquet.sql`)
Result: the 61 JSON files hold 83,464 bytes (244 KB on disk), `data/rates.parquet` has 13,713 bytes,
with the same 1,327 rows. Parquet is about 6 times smaller than the JSON content and about 18 times
smaller than the disk space of the JSON files. `du` counts disk blocks: on macOS every small file
takes at least one 4 KB block, so 61 files of about 1.4 KB take 244 KB.

**Why is Parquet so much smaller?** JSON repeats the field names in every record and stores
everything as text. Parquet stores the schema once, a date as a 4-byte number, and the data by
column: all 1,327 values of `base` sit next to each other, all `EUR`, so dictionary encoding stores
the value once and the whole column takes 53 bytes (`date` 5,340, `rate` 6,884). The same holds
for `quote`. Similar values next to each other also compress better.

**Why does the raw layer stay JSON?** Raw is what the source sent, byte for byte, so we can always
go back to the original. A conversion is already a transformation with decisions (types, which
fields), and a new field from the API would be lost silently. One file per month fits the ingest
and the watermark, and a Parquet file is rewritten as a whole, not appended to. The Parquet file is
derived and can be rebuilt with one command, so it is not in Git.

**Columns or rows?** A columnar format is faster for analytical queries that read a few columns
over many rows (average per month, MIN/MAX, a sum for a period): only the needed columns are read,
and min/max statistics skip parts that cannot pass a filter. A row format is faster for whole single
records: inserting one invoice, reading all fields of one customer by id, changing one row (OLTP,
an application database), and appending records one by one.

### Second quote currency (GBP) without changing the file layout: what breaks downstream?
1. **Ingest.** Only the request changes: `quotes=USD` becomes `quotes=USD,GBP`. The file name stays
   `YYYY-MM.json`, but a file now holds one record per (date, currency): about 42 to 46 per month,
   about 2,654 in total. Silent trap: the file name does not say which currencies are inside.
   `--since-last` fetches only from the watermark, so the old files would keep only USD and the
   folder would mix two kinds of files. A full run with FIRST LAST is needed, and nothing checks it.
2. **Checks.** `validate_response` would not fail: it only checks for a non-empty list whose records
   have `date` and `rate`, so a GBP record passes. That is a finding in itself: the ingest does not
   check that it got what it asked for. The load fails on "only EUR -> USD": rollback, the old table
   stays, exit code 1. Loud and safe, as it should be.
3. **Numbers and grain.** About 2,654 rows, still 1,303 dates; 2009-01-02 returns 2 rows. The lowest
   rate becomes a GBP rate (EUR/GBP was about 0.78 to 0.98), so the 1.1942 check fails. The highest
   stays 1.5120 only by chance. The grain changes from (source_file, date) to
   (source_file, date, quote).
4. **Downstream (P3).**
   - If `stg_rates` removes duplicates by date only, it keeps an arbitrary row: sometimes USD,
     sometimes GBP. Some invoices would be converted with about 0.85 instead of about 1.39, with no
     error and no failing test, and the numbers would look plausible. The most dangerous case.
   - If the duplicates stay, joining `fct_invoice` to the rate by date doubles every invoice: the
     fan-out from P1 (20,848.62 instead of 2,328.60), revenue doubled.
   - A `unique` test on `date` catches the second case, not the first. The first is caught only by a
     `quote = 'USD'` filter in staging or a test on the currency (`accepted_values`).

