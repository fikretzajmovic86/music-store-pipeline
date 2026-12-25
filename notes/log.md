# Learning log

## Day 1 (Wed 16 Dec 2026)

**Done**
- Self-check: SQL pass, Git pass, Python partly, command line partly. Filled in the "Start" column of the self-assessment (notes/self-assessment.md).
- Set up the project: public repo `music-store-pipeline`, uv, DuckDB CLI 2.0.1, Python 3.12 virtual environment with duckdb 2.0.1, requests and pytest.
- Created the folder layout, `requirements.txt` and `.gitignore`, and pushed the first commit to `main`.
- Downloaded `Chinook_Sqlite.sqlite` (v1.4.5) into `data/` and created the branch `p1-music-store`.

**Learned**
- `PATH` decides which program runs when several versions are installed. `which -a` lists all of them in order. On my Mac, a mise shim comes before the new uv in `~/.local/bin` and the Homebrew uv.
- `git config --show-origin` shows which config file a setting comes from. My work email comes from `~/.gitconfig-symphony` through `includeIf`.
- The DuckDB CLI and the Python package must be the same version, because a database file written by a newer version cannot be opened by an older one.
- `.gitignore` must exist before the first commit, so that `.venv/` and `data/` never reach the repository.

**Got stuck on**
- The warning that uv was "shadowed" by other commands in `PATH`. Solved by checking `which -a uv` and `uv --version`. I left mise and Homebrew unchanged because the client project may need them.
- Finding the Chinook file: it is a release asset, not a file in the repository code.

**Tomorrow (Day 2)**
- P1 steps 2 and 3: write `scripts/load_chinook.sql`, load 9 tables into `raw`, check the row counts, profile the tables and draw `docs/source-model.md`.
- Start questions 1 to 9.
- Catch-up: SQLBolt lessons 1 to 12.

## Day 2 (Thu 17 Dec 2026)

**Goals**
- [x] P1 step 2: `scripts/load_chinook.sql`, 9 tables in `raw`, script passes twice in a row
- [x] P1 step 3: profiling and `docs/source-model.md`, row counts match expected results
- [x] Questions 1 to 9 in `sql/p1/`, all match the expected results

**Done**
- Catch-up: SQLBolt lessons 1 to 12, DuckDB "SQLite Extension" and "Window Functions" pages,
  Python tutorial chapter 4 (evening).
- `scripts/load_chinook.sql`: attaches the SQLite file, creates schema `raw`, copies 9 tables.
  Runs twice in a row without errors.
- `docs/source-model.md`: grain, PK, FK, nulls and date ranges for 9 tables, Mermaid diagram.
  All 9 row counts match the expected results. InvoiceLineId is unique (2,240 / 2,240).
- Source attached `READ_ONLY`; `requirements.txt` pinned (duckdb, pytest, requests).
- Questions 1 to 5 in `sql/p1/`, each with the question, the grain of the result, the query and a check.
  All match the expected results: Q1 row counts, Q2 USA 13 / Canada 8 / Brazil 5 / France 5 / Germany 4,
  Q3 2,328.60 / 412 / 5.65, Q4 revenue per year, Q5 Iron Maiden 138.60 at the top.
- Q6 top genres (Rock 826.65 at the top), Q7 tracks never sold (1,519, same with NOT EXISTS and LEFT JOIN).
- Q8 revenue per support agent (Jane Peacock 833.04, 21 customers), Q9 who reports to whom
  (8 rows, Andrew Adams has no manager).
- `notes/answers.md`: P1 questions 1, 2 and 4 answered, question 3 answered for WHERE vs HAVING
  (QUALIFY on Day 3).

**Learned**
- Grain of `InvoiceLine`: one row is one track sold on one invoice (UnitPrice, Quantity).
- Fan-out: joining Invoice to InvoiceLine changes the grain to one row per line, so each
  invoice's `Total` is summed once per line. Check: `COUNT(*)` vs `COUNT(DISTINCT InvoiceId)` after the join.
- `ATTACH` connects the source. `USE` changes the database that statements write to, so it is not used here.
- A statement ends at `;`, not at a new line.
- `'...'` is a string (a file path), `"..."` is an identifier (a table or column name).
- A schema is a named group of tables in a database. The default is `main`.
- Reading a `Parser Error`: `LINE 1` is the first line of the statement, not of the file. `^` points at the problem.
- `CREATE OR REPLACE` instead of `IF NOT EXISTS`: raw must be an exact copy of the source,
  and every run gives the same result (idempotent).
- `SUMMARIZE` profiles a whole table at once, but `approx_unique` is an estimate.
  A primary key is proven with `COUNT(*)` vs `COUNT(DISTINCT ...)`.
- Self-reference: `Employee.ReportsTo` points to `Employee`, like `UIView.superview` is a `UIView`.
- Composite key: in PlaylistTrack, only PlaylistId and TrackId together are unique.
- Grain of a result: what one row of the query output represents (not the source table).
- `UNION ALL` stacks results; a text literal like `'Album' AS table_name` adds a label column.
  Column names come from the first `SELECT`.
- `AS` after a table in `FROM` is a table alias, not a column. Columns come only from the `SELECT` list.
- Subquery in `FROM`: a grouped query used as a table, e.g. to sum all groups as a check.
- Scalar subquery: `(SELECT COUNT(*) FROM ...)` inside `SELECT` returns one value.
- Check pattern: the sum over all groups (without `LIMIT`) must equal the known total.
- After joins, `COUNT(*)` must still equal the starting grain (2,240 lines): more rows means
  fan-out, fewer means the join dropped rows.
- Group by the key (`ArtistId`), not only the name, because two artists can share a name.
- Ties: add a second column to `ORDER BY` so the order is stable between runs.
- Money as DOUBLE shows `2328.6` instead of `2328.60`; round sums, and round at the end.
- "Never sold" needs rows without a match: `NOT EXISTS`, or `LEFT JOIN` + `WHERE right_pk IS NULL`.
  An inner join drops exactly those rows.
- `WHERE` runs after the join. `IS NULL` on the right table's PK keeps the unmatched rows;
  any other filter on the right table (e.g. `> 1`, `= 5`) drops the NULL rows and turns the LEFT JOIN
  into an inner join, because a comparison with NULL is never true.
- `COUNT(*)` on InvoiceLine counts sales (2,240), `COUNT(DISTINCT TrackId)` counts tracks (1,984).
- Two numbers with different grains in one row (revenue from invoices, count of customers):
  aggregate each at its own grain in a CTE (`WITH ... AS`), then join the results. Nothing multiplies.
- A check must test the output of the main query, not only the source table.
- Self-join: the same table twice with two aliases (`e` employee, `m` manager). `LEFT JOIN` keeps
  the employee without a manager.
- `COUNT(*) FILTER (WHERE ...)` counts only the rows that match a condition.
- `WHERE` filters rows before grouping, `HAVING` filters groups after grouping (can use aggregates).
- Window functions: `PARTITION BY` splits rows into groups and the function restarts in each group;
  `ORDER BY` inside `OVER` sets the numbering order, not the output order.
- `ROW_NUMBER()` needs a unique `ORDER BY`: add the key as a tie-breaker (customer 2 has
  invoices 1 and 196, both 1.98).
- `GROUP BY` changes the grain (one row per group); a window function keeps it (every row stays)
  and adds the group's value, so detail and total can sit in the same row.
- Window functions run after `WHERE`, so `rn = 1` is filtered in an outer query, a CTE, or with `QUALIFY`.
- Python: `else` on a loop runs only when the loop ends without `break`.
- Python: a default value is evaluated once, when the function is defined. A mutable default
  (`items=[]`) is shared between calls; use `items=None` and create the list inside.
- Python: in `def f(a, /, b, *, c)`, `a` is positional-only, `c` is keyword-only, `b` is either.
  Keyword-only options (e.g. `retries=3`) make calls readable.

**Got stuck on**
- The docs example uses `ATTACH ... ; USE sakila;`. Its goal is to read a SQLite file, mine is to
  copy it into another database, so `USE` would have sent `CREATE` statements into the SQLite file.
- `AS chinook` on its own line after `;` was a separate statement. The order is path, `AS name`, `(TYPE ...)`.
- `<Album>` placeholders copied literally gave `syntax error at or near "<"`.
- I first thought `Employee.ReportsTo` points to Artist. It points to Employee: the manager is an employee too.
- `SHOW TABLES` showed nothing: it lists only the current schema (`main`). `SHOW ALL TABLES` shows `raw`.
- In the DuckDB CLI a statement without `;` just waits for more input.
- `code file.sql` opens a tab, but the file exists only after `Cmd+S` (white dot = unsaved).

**Tomorrow (Day 3)**
- Core: questions 10 to 12 with checks (window functions, `QUALIFY`), P1 pull request,
  call the Frankfurter API by hand, Friday checkpoint and self-assessment.
- Stretch P1: months with falling revenue (`LAG`), best-selling track per genre with a tie decision,
  `EXPLAIN ANALYZE` on question 5.
- Catch-up: "Fundamentals of Data Engineering" chapter 1 (Python chapter 4 done on Day 2).
- answers.md: WHERE vs QUALIFY.

## Day 3 (Fri 18 Dec 2026)

**Goals**
- [x] P1 questions 10 to 12 in `sql/p1/`, with checks (window functions, `QUALIFY`)
- [x] answers.md: WHERE vs QUALIFY; P1 pull request opened and merged
- [x] Call the Frankfurter API by hand (P2 step 3)
- [x] Stretch P1: `LAG` (months with falling revenue), best-selling track per genre, `EXPLAIN ANALYZE` on Q5
- [x] Catch-up: "Fundamentals of Data Engineering" chapter 1
- [ ] Friday checkpoint (week 1 progress) and self-assessment check

**Done**
- Q10 top customer per country: 24 rows (Austria: Astrid Gruber 42.62, Brazil: Luís Gonçalves 39.62).
  Revenue summed as `DECIMAL(10,2)`, tie decision in a comment (UK: three customers with 37.62).
- Q11 revenue per month with a running total: 60 months, last running total 2,328.60.
- Q12 latest invoice per customer, with a subquery and with `QUALIFY`: 59 rows,
  from 2012-05-30 to 2013-12-22, both versions identical.
- answers.md: P1 question 3 complete (WHERE vs HAVING vs QUALIFY). All four P1 answers written.
- `load_chinook.sql` tested from an empty database: same 9 row counts.
- P1 pull request #1 reviewed (approve, three non-blocking nits) and merged into `main`.
  P1 "done when" list complete. Peer review with a colleague still to do when they are ready.
- P2 started on branch `p2-rates-ingestion`. Step 3, API by hand:
  `https://api.frankfurter.dev/v2/rates?from=2009-01-01&to=2009-01-12&base=EUR&quotes=USD&providers=ECB`
- P1 stretch on branch `p1-stretch`, merged with PR #2:
  - `stretch_01_revenue_drop.sql`: 13 months with lower revenue than the month before
    (13 drops + 46 without a drop = 59 comparisons, plus the first month).
  - `stretch_02_top_track_per_genre.sql`: one track per 24 genres with sales (Opera has none).
    Best-selling = units sold; ties broken by the earliest first sale, then TrackId;
    `tracks_tied_at_top` shows how many tracks share the top (Rock: 90).
  - `stretch_03_explain_q5.sql`: join order and the most expensive step of Q5.
- Catch-up: "Fundamentals of Data Engineering", chapter 1.
- P2 steps 4 to 7 (pulled forward from Monday): `scripts/ingest_rates.py` with retries, 429 /
  Retry-After, response validation, atomic writes and logging.
  Checkpoint 1 passed: 2008-12 to 2009-02 gives 3 files with 21, 22 and 21 records, twice in a row.
  The first run hit two real `ReadTimeout`s (30 s each); the retry after 2 s succeeded both times.
  After switching to bytes, a rerun of 2008-12 gave the same md5 as before: same content, new write.
- P2 step 8: `tests/test_ingest_rates.py`, 32 tests, all pass, no test calls the real API
  (fake session, injected `sleep`, `tmp_path`, saved response in `tests/fixtures/rates_2009-01.json`).
- P2 full run 2008-12 to 2013-12 and `scripts/load_rates.py` (full refresh of `raw.rates` in one
  transaction, checks before COMMIT, `source_file` column, only `*.json`). 39 tests pass.
  Checkpoint 2 passed: 61 files, 1,327 rows, 1,303 distinct dates, 2009-01-02 = 1.3866,
  2013-12-20 = 1.3655, lowest 1.1942 on 2010-06-08, highest 1.5120 on 2009-12-03.
  Second full run: `shasum -c` found all 61 files identical, load again 1,327 rows.
  The runs met 429, 5xx (503, 520, 522) and read timeouts; every month succeeded after retries.
- Stretch P2 (metadata column): `raw.rates` has `source_file` and `loaded_at`. Idempotency is claimed
  for the data columns; tests compare `SELECT * EXCLUDE (loaded_at)`. 40 tests pass.
- answers.md: all five P2 questions answered.
- Catch-up checked with questions: Python tutorial chapters 5 and 7, pytest "Get Started",
  requests quickstart, argparse, logging (read before; all answers correct).

**Decisions (P2)**
- `Retry-After`: an integer means wait that many seconds. A date, anything unexpected, or a missing
  header means wait the default 60 s and log a WARNING. Every wait is capped at 120 s.
  (A date could be parsed with `email.utils.parsedate_to_datetime`, but that needs the current time,
  and the API sends seconds.)
- `ingest_rates.py` design: pure, testable functions (`parse_month`, `month_range`, `month_bounds`,
  `month_file`, `retry_wait`, `should_retry`) separate from side effects (`fetch_month` with an
  injectable `sleep`, `write_atomic`, `main` returning an exit code). The response text is written
  unchanged.

**Learned**
- `ROW_NUMBER()` vs `RANK()` for ties: `ROW_NUMBER` gives exactly one row per group (the
  tie-breaker decides), `RANK` returns every tied row. Write the decision in a comment.
- Money as DOUBLE can break ties: three UK customers with 37.62 each sum to 37.620000000000005,
  37.620000000000005 and 37.62. Rank or compare money as `DECIMAL(10,2)`.
- Running total: `SUM(x) OVER (ORDER BY month)` over monthly sums (aggregate first, then the window).
  No `PARTITION BY`, because the whole period is one group.
- "Last" value: `arg_max(value, month)`, not `MAX(value)`. MAX is only the last value while the
  series never goes down.
- Missing months: `date_diff('month', first, last) + 1` must equal the number of month rows.
- `strftime(date, '%Y-%m')` gives text (sorts correctly because of the zero padding);
  `date_trunc('month', date)` keeps a date.
- Comparing two results: `A EXCEPT B` and `B EXCEPT A` must both be empty. One direction alone
  misses extra rows in the other result. Also count the result rows, not only the source.
- Evaluation order: FROM/JOIN → WHERE → GROUP BY → HAVING → window functions → QUALIFY → ORDER BY → LIMIT.
  WHERE cannot see window results; QUALIFY (DuckDB, Snowflake) or an outer query can.
- Frankfurter v2 returns a JSON list, one object per day: `date`, `base`, `quote`, `rate`.
- The ECB publishes rates on business days only: no rate on weekends (3-4 and 10-11 Jan 2009)
  or holidays (1 Jan).
- If the start of the range has no rate, the API also returns the last rate before it
  (2008-12-31, 1.3917, for a range from 2009-01-01). So a month file can hold the last day of the
  previous month: January 2009 has 21 business days but 22 rows. Raw keeps these duplicates;
  `stg_rates` removes them in P3 (1,327 rows, 1,303 dates).
  Checked: `from=2009-01-05` (a Monday with a rate) returns 6 rows starting on 2009-01-05,
  nothing earlier. The API adds the previous rate only when the start day has no rate.
- `LAG(x) OVER (ORDER BY month)` returns the previous ROW, not the previous month; NULL for the
  first row, and `x < NULL` is not true, so the first month drops out of the filter by itself.
  Checks must count ties as "no drop" (`>=`), or the sum misses months.
- A tie decision should make sense to the reader: `RANK()` gave 331 rows for 24 genres, which answers
  nothing. One row per group plus a column that shows how many rows are tied is honest and usable.
- `EXPLAIN ANALYZE`: read the plan bottom-up. The optimizer chooses the join order itself (for Q5 a
  "bushy" plan: Track ⨝ InvoiceLine and Album ⨝ Artist, then both joined on AlbumId). The written
  order does not decide how joins run. Timings on 1 MB of data are too coarse to compare operators.
- `||` vs `CONCAT` (peer review comment on PR #1): with a NULL part, `'a' || NULL` is NULL, but in
  DuckDB `CONCAT` skips NULLs. Q9: `||` gives NULL for Andrew Adams (no manager), `CONCAT` would
  give ' ' (a space) and `manager IS NULL` would no longer find him. Snowflake's `CONCAT` returns
  NULL like `||`, so `CONCAT` behaves differently on the two engines; `||` behaves the same.
- FoDE ch. 1, lifecycle: generation (Chinook, ECB via Frankfurter), ingestion (`load_chinook.sql`,
  `ingest_rates.py`), storage (`raw` schema, raw JSON files), transformation (P3 dbt), serving (marts).
  Profiling belongs to understanding the source system before building on it.
- Undercurrents: security, data management, DataOps, data architecture, orchestration, software
  engineering. This week: checks in every query (data management), `READ_ONLY` source (security,
  least privilege), branches, PRs and rerunnable scripts (software engineering). Orchestration
  comes in P6, DataOps/CI in P7.
- Upstream = teams and systems that produce data (app developers, source databases, APIs);
  downstream = analysts, data scientists, ML engineers, business users. As a mobile engineer I was
  upstream. What I would do differently in an app: treat event names and fields as a data contract,
  send a unique event ID (dedup), UTC timestamps (device and server time), app version and
  platform on every event, never reuse a field for a new meaning, mark personal data.
- Python for P2: a dict comprehension keeps the LAST value for a repeated key, silently.
  `with open(...)` always closes the file. `json.dump` writes to a file, `json.dumps` returns a string.
- requests: `params={...}` builds the query string; `response.status_code`,
  `response.headers.get("Retry-After")` (case-insensitive), always set `timeout`;
  handle 429 before `raise_for_status()`. Retry-After can also be an HTTP date, not only seconds.
- pytest finds `test_*.py` files and `test_*` functions; `tmp_path` gives each test a new empty
  folder, so tests never touch `data/raw/rates`.
- `logging` instead of `print` for messages about what the script does: levels, timestamps,
  and Airflow keeps the log of each task run.
- `requests.exceptions.ChunkedEncodingError` (connection broke mid-body) is not a `Timeout` or
  `ConnectionError`; catch it on its own. `requests.RequestException` is the parent of all requests errors.
- Raw files store `response.content` (bytes as received, after gzip decompression), not
  `response.text` (decoded with a guessed charset and encoded again).
- `fsync` before `os.replace`: `write()` only reaches the OS page cache; the file system may store the
  rename before the data, so after a power loss the new name could point to an empty file. Strict code
  would also fsync the folder after the rename.
- `os.replace` is atomic only within one file system, so the temp file goes in the same folder.
  Across file systems the rename fails (`Errno 18 Invalid cross-device link`), and a copy+delete
  (`shutil.move`) is not atomic.
- `requests` `timeout=30` is not a total limit: it is for connecting and for each wait between bytes.
  One request in the second run took 7 minutes before the ReadTimeout: a server that keeps sending a
  little never triggers it. Known limitation; a total limit per task comes from the orchestrator (P6).
- Load idempotency by full refresh: `CREATE OR REPLACE TABLE` from all files in one transaction;
  a failed check rolls back and keeps the old table.
- Invoice 1 (2009-01-01, a holiday) needs the last rate on or before its date: 2008-12-31.
- For P3 (`docs/design.md`): joining rates on the exact invoice date fails for weekend and
  holiday invoices (122 of 412 per the P3 expected results). A LEFT JOIN gives NULL euros,
  an INNER JOIN silently drops invoices. Rule: use the last published rate on or before the
  invoice date (invoice 412, Sunday 2013-12-22, uses Friday 2013-12-20).

**Got stuck on**

**Tomorrow (Day 4, Mon 21 Dec)**
- Stretch P2: watermark `--since-last` (design first), JSON to Parquet, second currency (GBP), Polars.
- Catch-up: "Fundamentals of Data Engineering" chapter 2.

## Day 4 (Mon 21 Dec 2026)

**Goals**
- [x] Stretch P2: `--since-last` watermark with gap filling, tests
- [x] Stretch P2: raw JSON to one Parquet file, compare sizes
- [x] Stretch P2: second quote currency (GBP) without changing the file layout; what breaks downstream?
- [x] Stretch P2: load step with Polars in lazy mode
- [x] Catch-up: "Fundamentals of Data Engineering" chapter 2
- [x] Peer review of PR #3 (P2) by a colleague: approved

**Decisions (P2 stretch: `--since-last`)**
- The watermark is read from the file names in `data/raw/rates` (only exact `YYYY-MM.json`).
  Raw files are the single source of truth: a file exists only if the month was fetched and
  validated. A state file could drift from the files; the `raw.rates` table would tie ingest to load.
- The watermark month itself is fetched again (the run starts AT the watermark, not after it).
  Without `datetime.now()` the script cannot know whether that month was complete when fetched.
  Deliberate deviation from the plan's "after it": one extra request, and a monthly run in P6
  completes a partial month.
- Arguments: `FIRST LAST` or `--since-last LAST`, mutually exclusive. LAST stays required; in P6
  the orchestrator passes it from the run's logical date.
- No raw files: error, exit 2 ("no raw files, run the first load with FIRST LAST").
  Watermark = LAST: fetch that month, exit 0. Watermark after LAST: nothing to do, WARNING, exit 0.
- Gaps: months missing between the oldest and the newest file are fetched in the same run, with a
  WARNING each, so the next regular run repairs an earlier failed month.

**Decisions (P2 stretch: Polars load)**
- Polars 2.2.0 has lazy readers (`scan_csv`, `scan_parquet`, `scan_ndjson`, ...) but no lazy reader
  for a JSON array; `scan_ndjson` needs one object per line. Options: (A) eager `pl.read_json` per
  file, then `pl.concat(...).lazy()` for the rest; (B) convert to NDJSON first; (C) make the ingest
  write NDJSON; (D) `scan_parquet` on `data/rates.parquet`.
- Chosen: A. Raw stays untouched (C breaks decision 9), no second copy of raw (B), no load from a
  derived file that can be stale (D). The data is small (83 KB, 61 files).
- Cost, written down: no projection or predicate pushdown into the reader, because reading is already
  done. For large data: a derived Parquet (or NDJSON) layer with `scan_parquet`, raw JSON as the source
  of truth.

**Done**
- `--since-last LAST` in `ingest_rates.py` (decision 10a to 10g in the docstring), 54 tests pass.
  Real runs: with all 61 files it fetched only 2013-12 (exit 0). With 2011-06 moved away it logged a
  WARNING for the gap, fetched 2011-06 and 2013-12 (exit 0); the new 2011-06 file is byte-identical
  to the old one (`cmp`), and `shasum -c` against Friday's checksums found no difference.
- `scripts/rates_to_parquet.sql`: 61 JSON files (83,464 bytes) to `data/rates.parquet` (13,713 bytes),
  1,327 rows, 1,303 dates, 61 source files. Answers in `answers.md` (P2 stretch).
- GBP analysis in `answers.md` (P2 stretch): what changes in ingest, which checks fail, the new grain,
  and what breaks silently in P3.
- From the GBP analysis: `validate_response` now checks base == EUR and quote == USD for every record
  (decision 11). A month with another currency fails at ingest and its old raw file stays.
  57 tests pass; a real `--since-last 2013-12` run still passes.
- `scripts/load_rates_polars.py`: eager read per file, lazy cast/select/sort, `loaded_at` added by
  DuckDB, transaction and checks shared with `load_rates.py` (`replace_and_check`).
  `scripts/compare_rates_loads.sql`: `EXCEPT ALL` in both directions = 0 rows, 1,327 rows each,
  same schema including `loaded_at` (TIMESTAMPTZ). polars, polars-runtime-32 and pyarrow pinned.
- All P2 stretch tasks done, merged with the `p2-stretch` pull request.
- Catch-up: "Fundamentals of Data Engineering", chapter 2.
- Peer review: a colleague reviewed PR #3 (P2) and approved it.
- P3 started early (planned for Wed 23 Dec), branch `p3-star-schema`. Part A step 1: `docs/design.md`,
  written before looking at the target. The five marts and their grain match the target. Differences:
  `int_rates_daily` (one row per calendar day) instead of the plan's `int_invoice_rates` (one row per
  invoice); no EUR on `fct_invoice_line`; question 4 answered with `billing_country`.
- Design decisions after review: `int_rates_daily` in standard SQL (candidates + `ROW_NUMBER()`,
  subquery instead of `QUALIFY`), because `ASOF JOIN` syntax differs on Snowflake (P4). No currency
  filter in `stg_rates`: `accepted_values` on the source `raw.rates` instead, before the dedup.
- P3 part A step 2: dbt-core 1.12.8 and dbt-duckdb 1.11.1 installed and pinned; dbt Core quickstart done.
  dbt project and `profiles.yml` in `dbt/` (no secrets), `dbt debug`: all checks passed.
- P3 part A steps 3 to 5: 10 sources with 22 tests (keys, `accepted_values` on base/quote), 10 staging
  views (snake_case, `CAST` to DATE and DECIMAL), 2 singular tests on the raw rates.
  `dbt build --select staging`: PASS=55. Checked in the database: stg_rates 1,303 rows (expected 1,303),
  stg_invoices 412 (sum 2,328.60 as DECIMAL), stg_invoice_lines 2,240, stg_tracks 3,503, stg_customers 59.
- P3 part B: `packages.yml` with dbt_utils 1.4.2 (`package-lock.yml` committed), `dim_date` with
  `dbt_utils.date_spine`: 1,826 days (expected 1,826), 522 weekend days, every invoice date present.
  `day_of_week_iso` checked against DuckDB's `isodow()` on all 1,826 days: 0 differences.
- `dim_track`: 3,503 rows, LEFT JOINs to album, artist, genre and media type; `unique` + `equal_rowcount`
  prove no track is added or lost, `not_null` on the four attributes. Natural key `track_id` (type 1),
  `design.md` updated to match.
- `int_rates_daily`: 1,826 days, candidates + `ROW_NUMBER()` (standard SQL). 2009-01-01 gets 2008-12-31
  (1.3917), 2013-12-22 gets 2013-12-20 (1.3655). The oldest rate used is 4 days old, on every Easter
  Monday (no rate on Good Friday and Easter Monday). Tests: `equal_rowcount` vs `dim_date`,
  `rate_date <= date_day`, control values, rate at most 4 days old. `dim_date` count test now compares
  with the calendar's own span instead of a fixed 1,826.
  Preview against stg_invoices: 122 invoices with rate_date <> invoice date, 1,733.53 EUR when rounded
  per invoice (both as expected).
- `fct_invoice`: line counts aggregated before the join, `total_eur` = ROUND(usd / rate, 2) cast to
  DECIMAL(10,2). Checked in the database, all as expected: 412 rows, 2,328.60 USD, 1,733.53 EUR
  (DECIMAL), 122 invoices with an earlier rate; invoice 1 = 2008-12-31, 1.3917, 1.98 USD, 1.42 EUR;
  invoice 412 = 2013-12-20, 1.3655, 1.99 USD, 1.46 EUR; euros per year 323.43, 362.16, 336.32,
  371.79, 339.83. Tests: keys, `equal_rowcount`, `relationships` to `dim_date`, control totals,
  every invoice equals the sum of its lines.
- `fct_invoice_line`: 2,240 rows (412 invoices), customer and date from `stg_invoices` (many-to-one),
  `amount_usd` DECIMAL(10,2), sum 2,328.60. Tests: key, `equal_rowcount`, `relationships` to
  `fct_invoice`, `dim_track` and `dim_date`, reconciliation raw = fct_invoice = fct_invoice_line
  (raw DOUBLE sum rounded and cast to DECIMAL(10,2) before comparing).
  Full `dbt build`: 15 models, 89 data tests, PASS=104. Marts are tables, staging and intermediate views.
- P3 step 12: P1 questions 4, 5 and 6 again over the marts, in `dbt/analyses/`. Same numbers as P1
  (checked by running the compiled SQL): years 449.46 / 481.45 / 469.58 / 477.53 / 450.58; Iron Maiden
  138.60 at the top; Rock 826.65 at the top. Q5 needs 1 join instead of 3, Q6 1 instead of 2; Q4 has one
  join more (to `dim_date`). Part B done.
- P3 step 17: dedup removed from `stg_rates` on purpose: `PASS=81 ERROR=1 SKIP=22`, only
  `unique_stg_rates_rate_date` failed (24 rows), `int_rates_daily` and `fct_invoice` with their tests
  skipped. Restored, `PASS=104`. Written up in `answers.md` (P3).
- P3 step 16: `assert_every_invoice_has_a_rate.sql` starts from `stg_invoices`, so it also catches an
  invoice missing from `fct_invoice` (which `not_null` cannot see) and says which invoice and why.
  Step 18: a description on every mart and every mart column; `dbt docs generate` and `dbt docs serve`,
  lineage graph read. Full build `PASS=105`. Part C done.
- Lineage (`dbt ls --select <model>+`): `stg_invoices` and `stg_invoice_lines` stop the most models
  (both facts and the three analyses); `dim_date` has the most tests depending on it (28). Matches the
  experiment: `stg_rates` stopped only the rates branch, `fct_invoice_line` was still built.
- P3 part D steps 19 and 20: snapshot `snap_customers` (YAML, strategy `check` with an explicit column
  list, `hard_deletes: invalidate`) in schema `analytics_snapshots`; `dim_customer` on top with
  `customer_key` = surrogate of (customer_id, dbt_valid_from), `valid_from`, `valid_to` (9999-12-31 for
  the current version), `is_current`. Build `PASS=115`. Checked: 59 rows, 59 current, 59 customers,
  every `valid_from` = the first snapshot run (21 Dec 2026). Customer 1 is Luís (with the accent).
- P3 steps 21 and 22: `scripts/simulate_second_load.sql` (customer 1 to Porto, Portugal; customer 2 new
  email; idempotent) and `scripts/check_second_load.sql`. All as expected: `dim_customer` 61 rows, 59
  current, 59 customers; customer 1 = Brazil (closed) and Porto, Portugal (current); a third build with
  no change still 61; `fct_invoice` joined to current customers 412 rows / 2,328.60; current country
  Brazil 28 / 150.48, Portugal 21 / 116.86. The trap reproduced: join on customer_id alone gives 426 rows
  / 2,405.84 (the 7 + 7 invoices of customers 1 and 2 counted twice; Brazil 35 / 190.10).
  Tried on purpose: `load_chinook.sql` again after the simulation gives 63 rows (three versions for
  customers 1 and 2): the snapshot cannot tell a reload from a real change.
- P3 "done when" from an empty database: `load_chinook.sql`, `load_rates.py`, `dbt build` (PASS=115)
  gives `dim_customer` 59 / 59 / 59; then `simulate_second_load.sql` and `dbt build` (PASS=115) give
  61 / 59 / 59, customer 1 Brazil (closed) and Porto (current), 412 / 2,328.60 with current customers,
  Brazil 28 / 150.48, Portugal 21 / 116.86, and the wrong join 426 / 2,405.84. The whole pipeline is
  reproducible.
- answers.md: all seven P3 questions answered. P3 core done.

**Learned**
- Watermark = the newest point already loaded. Reading it from the data itself (file names) keeps one
  source of truth; a separate state file can drift.
- Refetching the watermark month makes a run safe for a month that was still running when fetched.
- Gap filling makes a pipeline self-healing: the next regular run repairs a failed month.
- argparse: optional positionals (`nargs="?"`) plus a manual rule with `parser.error()` (exit 2) for
  "either FIRST LAST or --since-last LAST".
- `caplog` in pytest checks log messages.
- Parquet: schema once, typed values, data stored by column; dictionary encoding turns a column with
  one repeated value into a few bytes (`base`: 53 bytes for 1,327 rows). `parquet_metadata()` shows
  size and encoding per column.
- `du` counts disk blocks (4 KB minimum per file on macOS), not file content; use `wc -c` for bytes.
- A change in the source can break things loudly (a failing check) or silently (a plausible wrong
  number). The silent cases are the dangerous ones: dedup by date alone could keep a GBP rate and
  convert invoices with 0.85 instead of 1.39. A test on what a column may contain
  (`accepted_values`) catches what a `unique` test cannot.
- An ingest should check that it got what it asked for (base and quote), not only that the shape is right.
- Polars: `DataFrame` holds data and runs each step at once; `LazyFrame` is a plan, run by `.collect()`
  after optimization. `.explain()` shows the optimized plan (here the no-op `select` was folded away).
  Lazy pays off at read time (pushdown into `scan_*`), which needs a lazy reader for the format.
- `EXCEPT` removes duplicates, `EXCEPT ALL` counts them. With duplicate dates in raw, only `EXCEPT ALL`
  proves two tables are equal row for row.
- DuckDB reads a Polars DataFrame through Arrow (`con.register`), so `pyarrow` is a dependency.
- Shared logic (transaction and checks) lives in one function used by both loads, not in two copies.
- Grain follows the questions: invoice questions need an invoice fact, track questions a line fact.
- Rounding is a design decision: per invoice to cents, then sum (1,733.53 EUR expected). Converting
  and rounding each line does not add up to the invoice.
- SCD2 records history only from the first snapshot run (December 2026); it cannot rebuild 2009-2013.
  Event-time data written at the moment of the sale (`Invoice.BillingCountry`) answers "at the time of
  sale" better than a dimension version.
- dbt: `dbt_project.yml` configs apply only to models; a folder without models gives an "unused
  configuration paths" warning. Run dbt from the project folder (profiles.yml and relative paths).
- Generic test arguments go under `arguments:` in dbt 1.x now (e.g. `accepted_values`).
- `stg_rates` dedup: `ROW_NUMBER() OVER (PARTITION BY date ORDER BY source_file)` keeps the row from
  the date's own month file. A singular test proves the duplicate rows have the same rate, so the
  choice cannot change a result; another proves a rate never has more than 4 decimals before the
  `DECIMAL(10,4)` cast.
- `dbt build` = run models and their tests in dependency order.
- A flattened dimension: LEFT JOIN so a row never disappears silently, `not_null` so a missing attribute
  is loud, `unique` + `equal_rowcount` against the base model so the row count is proven.
- An assumption can be a test instead of a filter: "a rate is at most 4 days old" fails loudly when a
  raw month is missing, instead of silently dropping days.
- DuckDB: DECIMAL / DECIMAL gives a DOUBLE. `SUM(ROUND(usd / rate, 2))` came out as 1733.5300000000004;
  cast the result back to DECIMAL.
- DECIMAL * INTEGER stays exact in DuckDB but widens the type; cast back to the column type.
- Reconcile facts by summing each on its own grain and comparing the sums, never by joining first.
- Reconcile against raw, not only between the facts: both facts come from staging, so only raw shows
  money lost or added in staging.
- Hard-coded expected numbers in a test are an external reference on purpose; a test that computes
  them from the model only compares the model with itself.
- In a star schema, revenue by artist and by genre is the same query with a different `GROUP BY`
  attribute; the fan-out risk moves out of every query into tested models.
- A failing test makes dbt SKIP everything downstream. That protects tables (they keep the last good
  build), not views: a view reads its inputs at query time, so bad staging spreads at once through
  a chain of views and stops only at the first table.
- Snapshot strategy `check` compares column values (no reliable `updated_at` in Chinook); an explicit
  `check_cols` list decides what counts as a business change. A custom schema becomes
  `<target_schema>_<custom>` (`analytics_snapshots`).
- SCD2 validity is a half-open interval: `valid_from <= x and x < valid_to`. With `BETWEEN` (both ends
  included) a moment equal to `valid_to` matches two versions and fans out.
- A snapshot records every difference it sees: a reload of an old export looks like customers moving
  back. History is only as true as the loads it watches.
- After SCD2, join a fact to the current version (`is_current`) or to the version valid at the time;
  a join on the natural key alone fans out by the number of versions.
- `dbt show` adds its own LIMIT (default 5 rows), so a query with its own LIMIT fails; analyses are
  compiled by dbt (`ref()` works) but never built.
- `dim_date` is generated, not derived from sales: a calendar from the invoices would have no row for a
  day without sales. `date_spine` takes an exclusive end date.
- Weekday functions differ between warehouses (Sunday = 0 or 1, Snowflake's WEEK_START), so the ISO
  weekday is counted from a known Monday with `dbt.datediff` and `mod`.

**Got stuck on**
- `docs/design.md` was saved over with the first draft (a stale VS Code tab), 62 lines of reviewed
  decisions gone. Found in `git diff` before committing, restored with `git restore docs/design.md`.
  Lesson: read `git diff` before every commit, and reopen a file after restoring it.

**Tomorrow (Day 5, Tue 22 Dec)**
- Review and merge the P3 pull request (a colleague, or a review from Claude).
- Stretch P3, main task first: Spotify Tracks Dataset as a second source and entity matching
  with Chinook tracks (about 10 h). Then the short options: point-in-time join, incremental model,
  dbt unit test, `dim_employee`.

## Day 5 (Wed 23 Dec 2026)

**Goals**
- [x] P3 pull request: fix the review findings, merge
- [ ] Stretch P3: start the Spotify task: download, raw load, profile, design (code on Day 6)

**Done**
- Review of the P3 pull request (by Claude): `dbt build` rebuilt from an empty database on another
  machine, PASS=115 before and after the second load. Eight models broken on purpose on a copy: lost
  line, wrong cent, fan-out and compensating errors are caught; a wrong or missing `customer_id` (both
  facts) and an empty `billing_country` pass all 115 tests.
- Fixed: `not_null` and `relationships` to `dim_customer` on `customer_id` (both facts), `not_null` on
  `billing_country`. `dbt build` PASS=119; `design.md` now has "Design vs implementation" (facts carry
  `customer_id` and `invoice_date`, not `customer_key` and `date_key`).
- P3 merged into `main` (PR #5). Week 2 checkpoint reached: build from zero, 61 customer versions after
  the second load, seven answers written. Branch `p3-stretch` created.
- Spotify task, raw load and profile: `scripts/load_spotify.sql` (explicit types) and
  `scripts/profile_spotify.sql`. 114,000 rows, 89,741 track ids, 114 genres with exactly 1,000 rows each
  (all as in the plan). The text columns match an independent CSV reader on every row.
  The plan's reference point reproduced: 297 of 3,503 tracks match on lower + trim + first artist.
- Spotify task, design draft in `docs/design.md`, "Track matching": rules with a failing case for each,
  dedup in the intermediate layer, `match_method`, empty keys, duration as proof. Prototype result:
  299 exact (any listed artist, so 2 more than the plan) + 138 normalized = 437 of 3,503 (12.5%).

**Learned**
- Good tests on the money do not protect the links: break a model on purpose, column by column, to see
  what no test watches.
- `relationships` only looks for child values with no match, so a parent key that repeats (SCD2) is fine.
  It proves the customer exists in some version, not that the join does not fan out.
- Grain of the Spotify file: one row per track per genre list, and not even that is unique: 450 rows are
  exact copies (113,550 distinct track + genre). 16,299 track ids are in more than one genre, and for 720
  the popularity differs between their rows. One row has no artist, album or track name.
- Chinook has the same problem: 3,503 tracks, but only 3,345 distinct names per artist, so several
  store tracks can point to one Spotify track.
- A name match does not prove the same recording: 83 of the 437 matches differ by more than 10 seconds,
  mostly Chinook live albums, where "live" is in the album title and not in the track name.

**Got stuck on**

**Tomorrow (Day 6, Thu 24 Dec)**
- Stretch P3, Spotify task: close the open points of the design (same song or same recording, match rate
  test), then code: macro and the two staging models first. Reference point: 297 of 3,503 tracks (8.5%).

## Day 6 (Thu 24 Dec 2026)

**Goals**
- [x] Stretch P3, Spotify task: finish the design
- [x] Code: normalization macros, `stg_spotify_tracks`, dedup, `int_track_matched`, tests

**Done**
- Design decision: the goal is the same recording, not the same song. A name match counts only within
  10 s of duration. Only `remaster(ed)`, `mono` and `stereo` are removed as suffixes. By name 434 tracks
  match (299 exact, 135 normalized); after the duration rule 354 (258 + 96), 10.1% of 3,503.
- Review of the design (by Claude): all counts reproduced independently. Two findings: about 25 of the
  354 accepted matches are still Chinook live albums matched to a studio track within 10 s, and the
  match rate test must also look at the rate before the duration rule.
- Both findings are in the design: a second gate rejects a pair when only one side is live (26 pairs), so
  328 of 3,503 are accepted (242 exact + 86 normalized, 9.4%), and the match rate is measured before and
  after the gates. Numbers reproduced independently.
- Code, part 1: source `spotify_tracks`, `stg_spotify_tracks` (114,000 rows, 89,741 ids), macros
  `track_name_key` and `artist_key`, and 19 name checks in `analyses/check_name_keys.sql`, all ok.
- Suffix rule fixed: "Ruby Tuesday - Live / Remastered 2009" had the key of the studio track. The suffix
  now stays when it also has a word such as live, demo or edit. 27 name checks, all ok; still 299 / 434.
- Code, part 2 (dedup): `int_spotify_tracks` 89,741 rows, `int_spotify_track_artists` 123,424,
  `int_spotify_lookup` 222,108 (111,344 exact + 110,764 normalized). Full `dbt build` PASS=144.
- Models broken on purpose on a copy (by Claude): two rows per key, wrong grain and a missing `NULLIF`
  each fail the right test. Splitting `artists` on "," instead of ";" passes everything: test added
  (`artist_name` never contains ";").
- Code, part 3: `int_track_matched`, one row per Chinook track: 242 exact + 86 normalized accepted,
  80 rejected by duration, 26 by live mismatch, 3,069 without a name match = 3,503. Match rate test on
  both rates, plus a warning band. Full `dbt build` PASS=159.
- `int_track_matched` broken on purpose, seven ways (by Claude): join always true, INNER JOIN and a wrong
  duration unit fail; a join without the artist gives a warning. Duration gate off, live gate off and
  method order reversed passed every test, so three tests were added; each now fails the right one
  (42 rows, 26 rows, `exact` missing). Full `dbt build` PASS=162.
- Review of unmatched pairs (`analyses/unmatched_pairs.sql`, 20 pairs in `docs/design.md`, point 6). Rules
  changed: a bare live marker leaves the key and becomes a flag, punctuation becomes a space, a version
  suffix can be in brackets. Name matches 434 -> 483, accepted 328 -> 363 (243 exact + 120 normalized,
  10.4%). 35 new accepted matches, none lost. 43 name checks ok, full `dbt build` PASS=163.
- Review fix: `en vivo` was removed from the key but missing from the live flag (211 lookup rows counted as
  studio). The live words are now in one place, `macros/live_words.sql`. Still 483 / 363; 44 name checks.
  Warning band moved to 390-580 and 290-440 together with the reviewed rule change.

**Learned**
- A 100% match rate is a sign of a broken join: `ROW_NUMBER() = 1` hides the fan-out, so the row count
  and the `unique` test stay green.
- A later filter can hide that sign. With constant keys every track matches by name (3,503), but after
  the duration rule only 148 are left (4%), so a 0% / 100% test on the final result stays green.
- Seen on the real model: with a join that is always true, 290 tracks are accepted, inside the expected
  band (260 to 400). Only the name match rate (3,503 of 3,503) shows the error.
- Similarity is good for finding candidates to read, not for matching: two different songs score 0.945
  ("O Que Será (À Flor Da Terra)" and "(A Flor Da Pele)"), while a pattern in the misses gave 30 matches.
- One rule in two places drifts apart. A macro can return plain text, so a word list can live in one place.

**Got stuck on**

**Tomorrow (Day 7, Fri 25 Dec)**
- Finish the main stretch task: `dim_track_spotify` (3,503 rows; Spotify columns NULL for unmatched and
  rejected tracks), and answer what `popularity` means in that table.
- Then the short stretch tasks: point-in-time join (3 h), dbt unit test for the rate model (2 h).

## Day 7 (Fri 25 Dec 2026)

**Goals**
- [x] `dim_track_spotify`, the last part of the main stretch task
- [x] Short stretch tasks: point-in-time join, `dim_employee`, unit test for the rates, incremental
  `fct_invoice_line`
- [ ] P3 stretch pull request

**Done**
- Decision on `popularity` in `dim_track_spotify`: Spotify's score (0 to 100) of the one release the
  lookup picked, at the moment the dataset was exported. Type 1 is fine because the file is loaded once.
  It never explains the 2009-2013 sales. If it were loaded every day, it would be a fact table with one
  row per track per day, not SCD2.
- `dim_track_spotify`: 3,503 rows, 363 with Spotify attributes, 120 rejected matches without them.
- Point-in-time join: `customer_key` on `fct_invoice`, first versions valid from 1900-01-01 (assumption,
  marked by `is_valid_from_assumed`). Brazil 35 / 190.10 and Portugal 14 / 77.24 at the time of sale.
- `dim_employee` with history and the sales rep on `fct_invoice`: 146 / 140 / 126 invoices, 2,328.60 USD.
- Unit test for `int_rates_daily`: working day, Saturday, holiday. Fails when `<=` becomes `<`.
- `fct_invoice_line` incremental: 2,240 rows and 2,328.60 on every run.
- Review (by Claude): PASS=197 from an empty database (59 customer versions), after the second load (61)
  and on a third run (61). Broken on purpose: rejected matches with attributes, current customer instead of
  the version at the sale, no 1900 rule, `append` instead of `delete+insert`; each fails the right test.
  A changed rep and a new employee title after the sale leave the old sales with the old rep and title.
- Five review questions answered without the code (`notes/answers.md`, "P3 stretch"), and the point-in-time
  condition written from memory: correct.

**Learned**
- An incremental model with a business date filter fails in two ways: a late line on an old invoice is
  missing and the tests fail; a corrected old line keeps its old value, and a corrected `TrackId` passes
  every test because no count and no sum changes.

**Got stuck on**
