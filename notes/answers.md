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

## P3: Star schema with dbt

### 1. State the grain of each of your five mart tables in one sentence each.
- `fct_invoice`: one row per invoice (412).
- `fct_invoice_line`: one row per invoice line, i.e. one track sold on one invoice (2,240).
- `dim_customer`: one row per version of a customer, with exactly one current version per customer
  (59, then 61 after the second load).
- `dim_track`: one row per track (3,503), with album, artist, genre and media type flattened in.
- `dim_date`: one row per calendar day from 2009-01-01 to 2013-12-31 (1,826).

### 2. Why does fct_invoice have no track column?
An invoice has several tracks. A track column would change the grain to the line: `total_usd` would
repeat once per line and its sum would be 20,848.62 instead of 2,328.60. Track questions go through
`fct_invoice_line`. `fct_invoice` only holds aggregates of the lines (`line_count`,
`distinct_track_count`), computed before the join.

### 3. Why is dim_date generated and not derived from the invoices?
- A calendar from the invoices has no day without sales, so a report per day or month would silently
  skip the zeros.
- `int_rates_daily` needs every day, weekends included.
- A generated calendar does not depend on the facts, so a `relationships` test against it and a
  no-gaps test mean something.

### 4. What is the difference between source() and ref(), and what does dbt do with them?
- `source()` points to a table dbt does not build (loaders fill it). It is declared in `_sources.yml`
  and can have tests.
- `ref()` points to a dbt model or snapshot.
- At compile time dbt replaces both with the full name for the current target (e.g.
  `analytics_snapshots.snap_customers`) and builds the DAG from them: build order, lineage,
  selectors, and skipping downstream when a test fails. A table name written by hand is not seen as
  a dependency.

### 5. Why are staging models views and marts tables? When would that be a bad choice?
- Staging is a thin layer: a view is cheap, duplicates no data and is always fresh.
- Marts are heavier and read often: a table is cheaper per query and keeps the last good state
  (step 17).
- The price: bad data passes at once through a chain of views, up to the first table.
- A bad choice for staging: expensive logic read by many models, a warehouse like Snowflake where
  every query uses compute, or when a "firewall" is needed between layers.
- A bad choice for marts: very large data (then incremental models), or when users need fresher data
  than the last build.

### 6. Which of your tests would catch a fan-out? Which would catch a missing exchange rate?
Fan-out: `equal_rowcount` on both facts, `unique` on `invoice_id`, `assert_fct_invoice_control_totals`,
`assert_facts_reconcile` and `assert_fct_invoice_lines_add_up`. The SCD2 fan-out from step 21 is in a
query, not in a model, so no model test catches it; `scripts/check_second_load.sql` shows it.

Missing exchange rate:
- A day with no earlier rate at all drops out of `int_rates_daily`, so `equal_rowcount` against
  `dim_date` fails.
- An invoice that gets NULL fails `not_null` and `assert_every_invoice_has_a_rate`.
- A gap in the middle (a lost month) is filled silently with an older rate by the as-of rule. Only
  `assert_rate_at_most_4_days_old` catches it.
- One lost business day is not visible, because it looks like an ECB holiday.

### 7. Popularity of a track changes every day. Why would it be wrong to store it as a type 2 attribute of dim_track? Where would you store it?
- It changes every day, so type 2 would add a new version of every track on every build (3,503 rows
  a day, about 1.3 million a year). The dimension would grow like a fact table, and every join would
  need version logic or would fan out.
- Popularity is a measurement, not a description of the track. It belongs in a periodic fact table,
  `fct_track_popularity_daily` (grain: track x day).
- If only today's value is needed, it can be a type 1 column in `dim_track`, without history.

### A test seen failing on purpose (step 17)
Broken on purpose: the dedup filter in `stg_rates` (`where rn = 1`) commented out, then `dbt build`.

Prediction, written before the run: `unique` on `stg_rates.rate_date` fails with 24 rows; dbt skips
everything downstream (`int_rates_daily`, `fct_invoice` and their tests); `fct_invoice_line` is still
built, because it does not depend on the rates.

Result (21 Dec 2026, 14:39): `PASS=81 ERROR=1 SKIP=22`. The only failing test was
`unique_stg_rates_rate_date`: "Got 24 results, configured to fail if != 0". Skipped: the model
`int_rates_daily` and its 7 tests, the model `fct_invoice` and its 10 tests, `assert_facts_reconcile`,
and the `relationships` test from `fct_invoice_line` to `fct_invoice`. `fct_invoice_line` was built.
The prediction was right.

What SKIP means: dbt does not build models downstream of a failing test, so the bad staging data does
not spread into the marts; `fct_invoice`, a table, keeps its last good content. Repaired with
`git restore` and `dbt build`: `PASS=104` again.

What would have been silent without the test: today the numbers would stay right, because the
`ROW_NUMBER` in `int_rates_daily` picks one row per day and the duplicate rows carry the same rate.
That is luck in the design, not a guarantee. With different rates the choice would be arbitrary
(caught by `assert_duplicate_rate_dates_agree`), and a direct join on the date would fan out
(caught by the `unique` test at the source of the problem).

SKIP protects tables, not views. During the broken build `stg_rates` was rebuilt without the dedup
before its test failed, so it returned 1,327 rows with duplicates. `int_rates_daily` was "skipped",
but a view stores no data: it read the broken `stg_rates` at once. It still returned 1,826 correct
rows, only because its `ROW_NUMBER` swallows duplicates with the same rate: luck, not protection.
So my first claim ("bad staging does not spread into the marts") was not quite right: bad staging
spreads at once through a chain of views, whatever dbt skips. It stops only at the first table,
here `fct_invoice`, which kept the content of the last good build. A failing test only prevents the
next table from being rebuilt. If `int_rates_daily` were a table, the skip would have frozen it at
its last good state and the bad staging would have stopped there. The trade-off: a view is always
fresh, also when it is wrong; a table keeps the last good state, also when it is stale.

## P3 stretch

Review questions before the pull request, answered without looking at the code.

### 1. A customer moves on 10 March at noon. Which version do the invoices of 10 and 11 March get, and what would BETWEEN change?

The invoice of 10 March is compared as 10 March 00:00, so it gets the old version, even if it was
issued in the afternoon. The invoice of 11 March gets the new one. In practice a version starts when the
snapshot sees the change, not when the customer moved: with a nightly snapshot at 02:00, the invoice of
11 March still gets the old version.

`BETWEEN` changes nothing here. It matters only when a version boundary falls exactly on 00:00:00: the
invoice of that day then matches both versions, its revenue counts twice, and `unique` on `invoice_id`
fails.

### 2. Why is customer_key not a hash of valid_from?

`valid_from` is our rule, not data. If the rule changed, every first version would get a new hash.
Everything that stored the old key (an incremental model, an export, a BI cache) would point to nothing:
`relationships` would fail, or rows would silently drop out of an inner join. `fct_invoice` is rebuilt on
every run, so it would not break itself. The danger is outside it.

### 3. The customer's rep changes in 2027. How does an invoice from 2010 still find the old rep?

Through the customer version valid in 2010 (the first version, from 1900 until the change in 2027). It
still has the old `support_rep_id`, and from there to the employee version valid in 2010. This works only
because `support_rep_id` is in `check_cols` of the snapshot.

### 4. The source corrects an old line, then a new line arrives on an old invoice. When do the tests fail?

Checked on a copy of the database. The incremental filter misses both:

| Change in the source | Result |
|---|---|
| New line on an old invoice | `equal_rowcount` fails |
| Price corrected on the line only | `assert_fct_invoice_lines_add_up` fails (added in review) |
| Price corrected on the line and the invoice total | `assert_facts_reconcile` fails |
| `TrackId` corrected | nothing fails |

The tests compare counts and sums, so a correction that changes neither passes silently.

### 5. Why does the unit test need a working day, when Saturday and the holiday are the harder cases?

Saturday and the holiday have no rate of their own, so `<=` and `<` give the same result. Only a day with
its own rate tells the two operators apart, and that is the boundary of the rule "on or before the day".
