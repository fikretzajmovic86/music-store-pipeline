-- Q5: Which five artists have the highest revenue?
-- Grain of the result: one row = one artist, with revenue from invoice lines (top 5)

SELECT ar.Name                                    AS artist,
       ROUND(SUM(il.UnitPrice * il.Quantity), 2) AS revenue
FROM raw.InvoiceLine il
JOIN raw.Track  t  ON t.TrackId  = il.TrackId
JOIN raw.Album  al ON al.AlbumId = t.AlbumId
JOIN raw.Artist ar ON ar.ArtistId = al.ArtistId
GROUP BY ar.ArtistId, ar.Name
ORDER BY revenue DESC, artist
LIMIT 5;

-- Check: the joins must not change the grain (still 2,240 invoice lines),
-- and revenue over all artists (no LIMIT) must equal the total revenue (2,328.60)
SELECT COUNT(*)                                  AS joined_rows,
       ROUND(SUM(il.UnitPrice * il.Quantity), 2) AS revenue_all_artists
FROM raw.InvoiceLine il
JOIN raw.Track  t  ON t.TrackId  = il.TrackId
JOIN raw.Album  al ON al.AlbumId = t.AlbumId
JOIN raw.Artist ar ON ar.ArtistId = al.ArtistId;
