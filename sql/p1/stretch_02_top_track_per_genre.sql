-- Stretch 2: For each genre, which track sold best?
-- Grain of the result: one row = one genre, with its best-selling track
--
-- Decision "best-selling": units sold, SUM(Quantity) from InvoiceLine. Within one
-- genre all tracks have the same price, so revenue would give the same order.
--
-- Decision on ties: every invoice line has Quantity = 1, and no track sold more
-- than twice, so most genres have many tracks tied at the top (Rock: 90 tracks
-- with 2 units). RANK() would return 331 rows, which answers nothing.
-- We return ONE track per genre with ROW_NUMBER(), and break ties by the track
-- that was sold first (earliest first sale), then by TrackId. The column
-- tracks_tied_at_top shows how many tracks share the top, so the reader knows
-- how much the "winner" depends on the tie-breaker.

WITH track_sales AS (
    SELECT g.GenreId,
           g.Name                AS genre,
           t.TrackId,
           t.Name                AS track,
           SUM(il.Quantity)      AS units_sold,
           MIN(i.InvoiceDate)    AS first_sale
    FROM raw.InvoiceLine il
    JOIN raw.Invoice i ON i.InvoiceId = il.InvoiceId
    JOIN raw.Track   t ON t.TrackId   = il.TrackId
    JOIN raw.Genre   g ON g.GenreId   = t.GenreId
    GROUP BY g.GenreId, g.Name, t.TrackId, t.Name
),
ranked AS (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY GenreId
                              ORDER BY units_sold DESC, first_sale, TrackId) AS rn,
           COUNT(*) FILTER (WHERE units_sold = max_units)
               OVER (PARTITION BY GenreId)                                   AS tracks_tied_at_top
    FROM (SELECT *, MAX(units_sold) OVER (PARTITION BY GenreId) AS max_units
          FROM track_sales)
)
SELECT genre, track, units_sold, tracks_tied_at_top
FROM ranked
WHERE rn = 1
ORDER BY units_sold DESC, tracks_tied_at_top, genre;

-- Check: the result has one row per genre that has at least one sold track
-- (24 of 25 genres; Opera has no sales, so it has no row), and no genre twice
WITH track_sales AS (
    SELECT g.GenreId,
           g.Name                AS genre,
           t.TrackId,
           t.Name                AS track,
           SUM(il.Quantity)      AS units_sold,
           MIN(i.InvoiceDate)    AS first_sale
    FROM raw.InvoiceLine il
    JOIN raw.Invoice i ON i.InvoiceId = il.InvoiceId
    JOIN raw.Track   t ON t.TrackId   = il.TrackId
    JOIN raw.Genre   g ON g.GenreId   = t.GenreId
    GROUP BY g.GenreId, g.Name, t.TrackId, t.Name
),
ranked AS (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY GenreId
                              ORDER BY units_sold DESC, first_sale, TrackId) AS rn,
           COUNT(*) FILTER (WHERE units_sold = max_units)
               OVER (PARTITION BY GenreId)                                   AS tracks_tied_at_top
    FROM (SELECT *, MAX(units_sold) OVER (PARTITION BY GenreId) AS max_units
          FROM track_sales)
),
result AS (
    SELECT * FROM ranked WHERE rn = 1
)
SELECT (SELECT COUNT(*) FROM result)                         AS result_rows,
       (SELECT COUNT(DISTINCT GenreId) FROM result)          AS result_genres,
       (SELECT COUNT(DISTINCT t.GenreId)
        FROM raw.InvoiceLine il
        JOIN raw.Track t ON t.TrackId = il.TrackId)          AS genres_with_sales,
       (SELECT COUNT(*) FROM raw.Genre)                      AS all_genres,
       (SELECT string_agg(g.Name, ', ')
        FROM raw.Genre g
        WHERE NOT EXISTS (SELECT 1 FROM raw.Track t
                          JOIN raw.InvoiceLine il ON il.TrackId = t.TrackId
                          WHERE t.GenreId = g.GenreId))      AS genres_without_sales;
