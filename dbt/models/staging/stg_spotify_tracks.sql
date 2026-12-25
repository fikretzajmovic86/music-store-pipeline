-- One row per row of raw.spotify_tracks (114,000): renamed and typed only.
-- Source: Spotify tracks dataset (Hugging Face), loaded by scripts/load_spotify.sql.
--
-- Grain is NOT one row per track: a track_id repeats once per genre it was
-- collected under, and 450 rows are exact copies. Staging keeps every row
-- (equal_rowcount against the source); the reduction to one row per track
-- happens in int_spotify_tracks (design: Track matching, point 2).
--
-- * column00 (the pandas index of the export) is dropped: it has no meaning.
-- * track_id becomes spotify_track_id, so it is never confused with Chinook's
--   track_id once the two sources are joined.
-- * key and mode become musical_key and musical_mode: "key" reads like a
--   database key, and both names are generic words in SQL.
-- * Integers are INTEGER, not BIGINT: popularity 0-100, duration under
--   2^31 ms (about 24 days), key 0-11, mode 0/1, time_signature 0-5.
-- * The audio features stay DOUBLE: they are measurements, not money.
select
    track_id                                as spotify_track_id,
    artists,
    album_name,
    track_name,
    cast(popularity as integer)             as popularity,
    cast(duration_ms as integer)            as duration_ms,
    cast(explicit as boolean)               as is_explicit,
    cast(danceability as double)            as danceability,
    cast(energy as double)                  as energy,
    cast(key as integer)                    as musical_key,
    cast(loudness as double)                as loudness_db,
    cast(mode as integer)                   as musical_mode,
    cast(speechiness as double)             as speechiness,
    cast(acousticness as double)            as acousticness,
    cast(instrumentalness as double)        as instrumentalness,
    cast(liveness as double)                as liveness,
    cast(valence as double)                 as valence,
    cast(tempo as double)                   as tempo_bpm,
    cast(time_signature as integer)         as time_signature,
    track_genre                             as genre
from {{ source('raw', 'spotify_tracks') }}
