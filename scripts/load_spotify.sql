-- load_spotify.sql
-- Loads the Spotify tracks dataset (Hugging Face, maharshipandya/spotify-tracks-dataset)
-- into raw.spotify_tracks. Same rules as the Chinook load: full refresh with
-- CREATE OR REPLACE, every column of the file kept unchanged.
-- Run from the repo root:  duckdb data/music.duckdb -f scripts/load_spotify.sql
--
-- Types are given explicitly (auto_detect = false), not guessed: DuckDB's sniffer
-- decides from the content, so a future file with e.g. a text value in a number
-- column would silently change the table's types (lesson from load_rates.py).
-- With fixed types a file that does not fit fails the load instead.
--
-- The first column has no name in the header: it is the row index left over from
-- the pandas export (0 .. 113999). Raw keeps it, under the name DuckDB itself
-- gives an unnamed column (column00); staging can drop it.

CREATE SCHEMA IF NOT EXISTS raw;

CREATE OR REPLACE TABLE raw.spotify_tracks AS
SELECT *
FROM read_csv(
    'data/raw/spotify/dataset.csv',
    auto_detect = false,
    header = true,
    delim = ',',
    quote = '"',
    escape = '"',
    columns = {
        'column00':         'BIGINT',
        'track_id':         'VARCHAR',
        'artists':          'VARCHAR',
        'album_name':       'VARCHAR',
        'track_name':       'VARCHAR',
        'popularity':       'BIGINT',
        'duration_ms':      'BIGINT',
        'explicit':         'BOOLEAN',
        'danceability':     'DOUBLE',
        'energy':           'DOUBLE',
        'key':              'BIGINT',
        'loudness':         'DOUBLE',
        'mode':             'BIGINT',
        'speechiness':      'DOUBLE',
        'acousticness':     'DOUBLE',
        'instrumentalness': 'DOUBLE',
        'liveness':         'DOUBLE',
        'valence':          'DOUBLE',
        'tempo':            'DOUBLE',
        'time_signature':   'BIGINT',
        'track_genre':      'VARCHAR'
    }
);

SELECT COUNT(*) AS rows_loaded FROM raw.spotify_tracks;
