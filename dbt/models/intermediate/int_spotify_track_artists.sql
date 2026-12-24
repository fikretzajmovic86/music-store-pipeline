-- One row per (Spotify track, artist): 123,424 rows from 89,740 tracks.
-- Design: docs/design.md, "Track matching", point 2, step 2.
--
-- artists holds several artists separated by ';' (30,075 source rows, up to
-- 38 artists). Splitting it changes the number of rows, which is why it happens
-- here and not in staging, and why the match keys are computed here: the
-- artist key only exists after the split, and the whole match key (name +
-- artist) is built in one place per source. Chinook builds its key with the
-- SAME macros in int_track_matched.
--
-- The track with no artists (index 65900 in the file) gives no row: splitting
-- NULL gives nothing. A key that normalizes to '' is NULL (macros end in
-- NULLIF), so it can never join.
--
-- Portability: unnest(string_split()) is DuckDB. Snowflake writes it as
-- LATERAL FLATTEN(input => SPLIT(artists, ';')); a macro for P4.
with tracks as (
    select spotify_track_id, artists, track_name, popularity, duration_ms
    from {{ ref('int_spotify_tracks') }}
    where artists is not null
),

split as (
    select
        t.spotify_track_id,
        t.track_name,
        t.popularity,
        t.duration_ms,
        trim(a.artist_name)                     as artist_name,
        a.artist_position
    from tracks as t,
        unnest(string_split(t.artists, ';')) with ordinality as a(artist_name, artist_position)
)

select
    spotify_track_id,
    artist_position,                                         -- 1 = first artist in the list
    artist_name,
    track_name,
    popularity,
    duration_ms,
    {{ artist_key('artist_name') }}                          as artist_key,
    nullif(lower(trim(track_name)), '')                      as name_key_exact,
    {{ track_name_key('track_name') }}                       as name_key_normalized,
    {{ track_name_has_removed_suffix('track_name') }}        as has_removed_suffix
from split
