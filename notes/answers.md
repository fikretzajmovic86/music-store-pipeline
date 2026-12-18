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

Early notes from step 3 (calling the API by hand). To be completed when P2 is done.

### 1. What does idempotent mean, and how did you make this script idempotent?
___

### 2. Why does the raw layer keep the duplicate dates?
When a month starts on a weekend or holiday, the API also returns the last rate before it, so
that date is in two month files (2008-12-31 is in the December and the January file). This is
not an error. The raw layer keeps the data exactly as it arrived; the duplicates are removed in
one place later, in `stg_rates` (1,327 raw rows, 1,303 distinct dates).

### 3. Invoices start on 1 January 2009. Why does the range start in December 2008?
1 January 2009 is a holiday with no ECB rate. Invoice 1 needs the last published rate on or
before its date, which is 2008-12-31 (1.3917). Without December 2008 that rate would be missing.

### 4. What would change if the API offered only "latest rates" and no history?
___

### 5. Which parts of your script are tested, which are not, and why?
___
