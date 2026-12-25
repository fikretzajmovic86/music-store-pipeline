-- Spotify attributes per Chinook track: one row per Chinook track (3,503),
-- the same grain as dim_track. Design: docs/design.md, "Track matching",
-- "Output and tests".
--
-- Attributes come ONLY for an accepted match (is_matched = true, 363 tracks).
-- For every other track they are NULL, including the 120 name matches the
-- gates rejected (93 duration, 27 live_mismatch): those Spotify tracks are
-- another recording, and their numbers would be wrong for this track.
-- spotify_track_id is NULL for them too, so nobody can join the rejected
-- release by accident; int_track_matched keeps it for the audit.
--
-- popularity: Spotify's 0-100 score of the chosen release, at the moment the
-- public dataset was exported (max over its genre rows). A one-off snapshot,
-- type 1, never reloaded: it describes the release on that date, not Chinook
-- sales and not the track over time. Never use it to explain 2009-2013 revenue.
--
-- Several Chinook tracks can share one Spotify track (8 Spotify tracks among
-- the 363). The grain stays one row per Chinook track and no money is joined
-- through this table, so that cannot fan out revenue.
with matched as (
    select * from {{ ref('int_track_matched') }}
),

spotify as (
    select * from {{ ref('int_spotify_tracks') }}
)

select
    m.track_id,
    m.is_matched,
    m.match_method,
    m.rejected_reason,
    case when m.is_matched then m.spotify_track_id end as spotify_track_id,
    s.track_name                                       as spotify_track_name,
    s.album_name                                       as spotify_album_name,
    s.artists                                          as spotify_artists,
    s.popularity,
    s.is_explicit,
    s.danceability,
    s.energy,
    s.musical_key,
    s.loudness_db,
    s.musical_mode,
    s.speechiness,
    s.acousticness,
    s.instrumentalness,
    s.liveness,
    s.valence,
    s.tempo_bpm,
    s.time_signature
from matched as m
left join spotify as s
    on  s.spotify_track_id = m.spotify_track_id
    and m.is_matched
