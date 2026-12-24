-- One row per Spotify track (89,741), from stg_spotify_tracks (114,000 rows).
-- Design: docs/design.md, "Track matching", point 2, step 1.
--
-- stg_spotify_tracks has one row per (track, genre it was collected under),
-- plus 450 exact copies. Every descriptive column (artists, album, name,
-- duration, audio features) is identical within one spotify_track_id: the
-- singular test assert_spotify_descriptive_columns_constant keeps that true.
-- So MIN() just picks the one value; it is deterministic and portable
-- (ANY_VALUE would also work, but says less about the assumption).
--
-- Only popularity differs (720 tracks): the genres were collected at different
-- moments. Rule: popularity = MAX over the track's rows; popularity_min keeps
-- the spread visible.
--
-- is_explicit: MIN/MAX on BOOLEAN is not portable (Snowflake), so it goes
-- through 1/0.
select
    spotify_track_id,
    min(artists)                                          as artists,
    min(album_name)                                       as album_name,
    min(track_name)                                       as track_name,
    min(duration_ms)                                      as duration_ms,
    max(case when is_explicit then 1 else 0 end) = 1      as is_explicit,
    min(danceability)                                     as danceability,
    min(energy)                                           as energy,
    min(musical_key)                                      as musical_key,
    min(loudness_db)                                      as loudness_db,
    min(musical_mode)                                     as musical_mode,
    min(speechiness)                                      as speechiness,
    min(acousticness)                                     as acousticness,
    min(instrumentalness)                                 as instrumentalness,
    min(liveness)                                         as liveness,
    min(valence)                                          as valence,
    min(tempo_bpm)                                        as tempo_bpm,
    min(time_signature)                                   as time_signature,
    max(popularity)                                       as popularity,
    min(popularity)                                       as popularity_min,
    count(distinct genre)                                 as genre_count
from {{ ref('stg_spotify_tracks') }}
group by spotify_track_id
