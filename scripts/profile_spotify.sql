-- profile_spotify.sql
-- Profiling of raw.spotify_tracks (P3 stretch). Run from the repo root:
--   duckdb data/music.duckdb -f scripts/profile_spotify.sql
-- Needs raw.Artist (Chinook) in the same database for query 6.

-- 1. Size: rows, distinct tracks, genres (plan: 114,000 / 89,741 / 114).
SELECT COUNT(*)                    AS row_count,
       COUNT(DISTINCT track_id)    AS distinct_tracks,
       COUNT(DISTINCT track_genre) AS genres
FROM raw.spotify_tracks;

-- 1b. Rows per genre: every genre has exactly 1,000 rows (114 x 1,000 = 114,000).
SELECT MIN(n) AS min_rows_per_genre, MAX(n) AS max_rows_per_genre
FROM (SELECT track_genre, COUNT(*) AS n FROM raw.spotify_tracks GROUP BY track_genre);

-- 2. Grain. When a track_id repeats, which columns differ between its rows?
--    A column counts as "differs" for a track if it has more than one value there.
SELECT COUNT(*)                                     AS repeated_track_ids,
       MAX(n)                                       AS max_rows_per_track,
       SUM(CASE WHEN n_genre   > 1 THEN 1 ELSE 0 END) AS differ_in_genre,
       SUM(CASE WHEN n_pop     > 1 THEN 1 ELSE 0 END) AS differ_in_popularity,
       SUM(CASE WHEN n_other   > 1 THEN 1 ELSE 0 END) AS differ_in_anything_else
FROM (
    SELECT track_id,
           COUNT(*)                     AS n,
           COUNT(DISTINCT track_genre)  AS n_genre,
           COUNT(DISTINCT popularity)   AS n_pop,
           COUNT(DISTINCT (artists, album_name, track_name, duration_ms, explicit,
                           danceability, energy, key, loudness, mode, speechiness,
                           acousticness, instrumentalness, liveness, valence,
                           tempo, time_signature)) AS n_other
    FROM raw.spotify_tracks
    GROUP BY track_id
    HAVING COUNT(*) > 1
);

-- 2b. Is (track_id, track_genre) unique? No: 450 rows are exact copies of
--     another row (every column except the index column00).
SELECT COUNT(*)                                                    AS row_count,
       COUNT(DISTINCT (track_id, track_genre))                     AS distinct_track_genre,
       (SELECT COUNT(*) FROM (SELECT DISTINCT * EXCLUDE (column00)
                              FROM raw.spotify_tracks))            AS distinct_rows_without_index
FROM raw.spotify_tracks;

-- 2c. Example: the track with the most rows (one per genre it was listed under).
SELECT track_id, track_genre, popularity, artists, track_name
FROM raw.spotify_tracks
WHERE track_id = '6S3JlDAGk3uu3NtZbPnuhS'
ORDER BY track_genre;

-- 3. NULLs in the text columns.
SELECT SUM(CASE WHEN track_name IS NULL THEN 1 ELSE 0 END) AS null_track_name,
       SUM(CASE WHEN artists    IS NULL THEN 1 ELSE 0 END) AS null_artists,
       SUM(CASE WHEN album_name IS NULL THEN 1 ELSE 0 END) AS null_album_name
FROM raw.spotify_tracks;

SELECT column00, track_id, artists, album_name, track_name, track_genre
FROM raw.spotify_tracks
WHERE track_name IS NULL OR artists IS NULL OR album_name IS NULL;

-- 4. Several artists in one column, separated by ';'.
SELECT SUM(CASE WHEN artists LIKE '%;%' THEN 1 ELSE 0 END)     AS rows_with_several_artists,
       COUNT(DISTINCT CASE WHEN artists LIKE '%;%' THEN track_id END) AS tracks_with_several_artists,
       MAX(len(string_split(artists, ';')))                     AS max_artists_on_one_row
FROM raw.spotify_tracks;

-- 5/6. The same song under several track_ids (single, album, compilation),
--      for artists that are also in Chinook (exact name match, one artist per row).
WITH tracks AS (
    SELECT DISTINCT track_id, artists, album_name, track_name, popularity, duration_ms
    FROM raw.spotify_tracks
    WHERE artists IS NOT NULL
),
chinook_artists AS (
    SELECT DISTINCT lower(Name) AS artist FROM raw.Artist
)
SELECT t.artists, t.track_name,
       COUNT(DISTINCT t.track_id)  AS track_ids,
       list(DISTINCT t.album_name) AS albums
FROM tracks AS t
JOIN chinook_artists AS a ON lower(t.artists) = a.artist
GROUP BY t.artists, t.track_name
HAVING COUNT(DISTINCT t.track_id) > 1
   AND bool_or(lower(t.album_name) = lower(t.track_name))   -- one of them is a single
ORDER BY t.artists, t.track_name;

-- 6b. The example in detail: Red Hot Chili Peppers, "Eddie".
SELECT DISTINCT track_id, album_name, track_name, popularity, duration_ms
FROM raw.spotify_tracks
WHERE artists = 'Red Hot Chili Peppers' AND track_name = 'Eddie'
ORDER BY popularity DESC;
