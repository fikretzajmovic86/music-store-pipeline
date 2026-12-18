-- Stretch 3: EXPLAIN ANALYZE on Q5 (top five artists by revenue)
-- The plan is read bottom-up: table scans at the bottom, the result at the top.
--
-- 1. Join order. I wrote InvoiceLine -> Track -> Album -> Artist, a chain.
--    DuckDB does it differently (a "bushy" plan):
--      a) Track JOIN InvoiceLine on TrackId            -> 2,240 rows
--      b) Album JOIN Artist on ArtistId (separately)   -> 347 rows
--      c) result a) JOIN result b) on AlbumId          -> 2,240 rows
--    The optimizer chooses the order itself from table sizes. The order in
--    which I write the joins does not decide how they run.
--
-- 2. Rows through the joins: 2,240 after the first join and 2,240 after the
--    last one, so no join multiplies rows (no fan-out). Album x Artist gives
--    347 rows = one per album. The Track scan reads only 1,984 rows: a dynamic
--    filter built from InvoiceLine skips tracks that were never sold.
--    The Hash Group By then reduces 2,240 rows to 165 artists, and Top N to 5.
--
-- 3. Most expensive step: Top N (10 ms) in my run; all other operators show 0 µs.
--    On a second run a different operator can show the 10 ms. The timer's
--    resolution is too coarse for data this small, so no operator is really
--    expensive here.
--
-- 4. Why it is fast anyway: the data is tiny (about 1 MB, one row group per
--    table), DuckDB runs in-process with no network, reads only the columns it
--    needs (columnar storage), and uses hash joins, which read each table once.

EXPLAIN ANALYZE
SELECT ar.Name                                    AS artist,
       ROUND(SUM(il.UnitPrice * il.Quantity), 2) AS revenue
FROM raw.InvoiceLine il
JOIN raw.Track  t  ON t.TrackId  = il.TrackId
JOIN raw.Album  al ON al.AlbumId = t.AlbumId
JOIN raw.Artist ar ON ar.ArtistId = al.ArtistId
GROUP BY ar.ArtistId, ar.Name
ORDER BY revenue DESC, artist
LIMIT 5;
