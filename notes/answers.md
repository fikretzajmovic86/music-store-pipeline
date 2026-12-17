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

**WHERE vs QUALIFY.** ___ (after window functions, Day 3)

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
