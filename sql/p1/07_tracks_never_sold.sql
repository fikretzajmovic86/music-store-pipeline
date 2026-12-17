-- Q7: How many tracks were never sold?
-- Grain of the result: one row = the whole Track table, with the number of tracks that have no invoice line

SELECT COUNT(*) AS never_sold
FROM raw.Track t
WHERE NOT EXISTS (
    SELECT 1 FROM raw.InvoiceLine il WHERE il.TrackId = t.TrackId
);

-- Check: sold tracks + never sold tracks must equal all tracks (3,503),
-- and the LEFT JOIN way must give the same number as NOT EXISTS
SELECT (SELECT COUNT(DISTINCT TrackId) FROM raw.InvoiceLine) AS sold_tracks,
       COUNT(*)                                              AS never_sold_left_join,
       (SELECT COUNT(*) FROM raw.Track)                      AS all_tracks
FROM raw.Track t
LEFT JOIN raw.InvoiceLine il ON il.TrackId = t.TrackId
WHERE il.InvoiceLineId IS NULL;
