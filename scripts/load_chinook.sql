-- Loads Chinook (SQLite) into the raw schema in data/music.duckdb.
-- Run from the repository root:
--   duckdb data/music.duckdb -f scripts/load_chinook.sql

-- 1. SQLite extension

INSTALL AND LOAD sqlite;

-- 2. Attach data/Chinook_Sqlite.sqlite as the source, read only (no USE)

ATTACH 'data/Chinook_Sqlite.sqlite' AS chinook (TYPE SQLITE, READ_ONLY);

-- 3. Schema raw

CREATE SCHEMA IF NOT EXISTS raw;

-- 4. Copy 9 tables (all except Playlist and PlaylistTrack)
--    CREATE OR REPLACE: raw must be an exact copy of the source.
--    Every run gives the same result (idempotent), even after manual
--    changes to raw (e.g. simulate_second_load.sql in P3).
--    IF NOT EXISTS would silently keep an old, changed table.

CREATE OR REPLACE TABLE raw.Album AS SELECT * FROM chinook.Album;
CREATE OR REPLACE TABLE raw.Artist AS SELECT * FROM chinook.Artist;
CREATE OR REPLACE TABLE raw.Customer AS SELECT * FROM chinook.Customer;
CREATE OR REPLACE TABLE raw.Employee AS SELECT * FROM chinook.Employee;
CREATE OR REPLACE TABLE raw.Genre AS SELECT * FROM chinook.Genre;
CREATE OR REPLACE TABLE raw.Invoice AS SELECT * FROM chinook.Invoice;
CREATE OR REPLACE TABLE raw.InvoiceLine AS SELECT * FROM chinook.InvoiceLine;
CREATE OR REPLACE TABLE raw.MediaType AS SELECT * FROM chinook.MediaType;
CREATE OR REPLACE TABLE raw.Track AS SELECT * FROM chinook.Track;
