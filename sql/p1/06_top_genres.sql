-- Q6: Which five genres have the highest revenue?
-- Grain of the result: one row = one genre, with revenue from invoice lines (top 5)

SELECT g.Name                                    AS genre,
       ROUND(SUM(il.UnitPrice * il.Quantity), 2) AS revenue
FROM raw.InvoiceLine il
JOIN raw.Track t ON t.TrackId = il.TrackId
JOIN raw.Genre g ON g.GenreId = t.GenreId
GROUP BY g.GenreId, g.Name
ORDER BY revenue DESC, genre
LIMIT 5;

-- Check: the joins must not change the grain (still 2,240 invoice lines),
-- and revenue over all genres (no LIMIT) must equal the total revenue (2,328.60)
SELECT COUNT(*)                                  AS joined_rows,
       ROUND(SUM(il.UnitPrice * il.Quantity), 2) AS revenue_all_genres
FROM raw.InvoiceLine il
JOIN raw.Track t ON t.TrackId = il.TrackId
JOIN raw.Genre g ON g.GenreId = t.GenreId;
