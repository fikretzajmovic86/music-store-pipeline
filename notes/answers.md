# Answers

Written in my own words before reading Appendix B.

## P1: Ask the music store

### 1. What is the grain of Invoice, and what is the grain of InvoiceLine? What is the grain of your result in question 5?
- Invoice: one row is one invoice.
- InvoiceLine: one row is one track sold on one invoice. It is one sale of a track, not one track:
  the same track can be sold many times, so its TrackId appears in many rows.
- Result of question 5: one row is one artist, with that artist's revenue from invoice lines.

### 2. Why did the fan-out in the first "watch out" note not produce an error?
What I know so far: after joining Invoice to InvoiceLine, one row is one invoice line, so each
invoice's `Total` repeats once per line and `SUM(Total)` counts it several times.
Why there is no error: ___

### 3. What is the difference between WHERE and HAVING, and between WHERE and QUALIFY?
___ (after window functions, Day 3)

### 4. A track's artist is found through its album. When would that give the wrong artist?
___

## Notes from working on P1

### LEFT JOIN with a filter in WHERE (question 7)
`WHERE` runs after the join. The LEFT JOIN keeps every track; for tracks with no sale, all
InvoiceLine columns are NULL. `WHERE il.InvoiceLineId IS NULL` keeps exactly those rows, so it
works. A filter such as `il.UnitPrice > 1` would drop the NULL rows, because a comparison with
NULL is never true, and the LEFT JOIN would act like an inner join. InvoiceLineId is the primary
key, so it is never NULL in a real row: NULL there can only mean "no match".
