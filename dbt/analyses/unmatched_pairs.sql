-- For every Chinook track WITHOUT a name match whose artist is on Spotify,
-- the most similar Spotify name of the same artist. 2,199 tracks with the
-- rules before this review; 2,150 after (49 now have a name match).
-- Purpose: read the near misses and look for patterns the name rules miss
-- (design: "Track matching", review of unmatched pairs). Not a model: nothing
-- depends on it, and similarity is never used to match.
--   dbt show --select unmatched_pairs --limit 60 --output json
--
-- Candidates come from int_spotify_lookup (normalized method): one row per
-- Spotify name key and artist, the same release a match would pick.
-- Similarity: jaro_winkler_similarity on the normalized keys (0..1).
-- Ties (same similarity): smaller duration difference first, then smaller
-- spotify_track_id, then is_live, so the result never depends on luck.
with unmatched as (
    select
        m.track_id,
        t.track_name                                 as chinook_name,
        al.album_title                               as chinook_album,
        ar.artist_name,
        t.milliseconds,
        m.name_key_normalized                        as chinook_key,
        {{ artist_key('ar.artist_name') }}           as artist_key
    from {{ ref('int_track_matched') }} as m
    join {{ ref('stg_tracks') }}  as t  on t.track_id  = m.track_id
    join {{ ref('stg_albums') }}  as al on al.album_id  = t.album_id
    join {{ ref('stg_artists') }} as ar on ar.artist_id = al.artist_id
    where not m.is_matched
      and m.rejected_reason is null                 -- no name match at all
),

on_spotify as (
    select u.*
    from unmatched as u
    where u.artist_key in (select artist_key from {{ ref('int_spotify_track_artists') }})
),

candidates as (
    select
        u.*,
        l.track_name                                 as spotify_name,
        l.spotify_track_id,
        jaro_winkler_similarity(u.chinook_key, l.name_key)   as similarity,
        abs(u.milliseconds - l.duration_ms)          as duration_diff_ms,
        row_number() over (
            partition by u.track_id
            order by
                jaro_winkler_similarity(u.chinook_key, l.name_key) desc,
                abs(u.milliseconds - l.duration_ms),
                l.spotify_track_id,
                l.is_live
        ) as rn
    from on_spotify as u
    join {{ ref('int_spotify_lookup') }} as l
        on l.match_method = 'normalized'
       and l.artist_key = u.artist_key
)

select
    chinook_name,
    spotify_name,
    artist_name,
    chinook_album,
    round(similarity, 3)                             as similarity,
    round(duration_diff_ms / 1000.0, 1)              as duration_diff_s,
    track_id,
    spotify_track_id,
    count(*) over ()                                 as tracks_in_group
from candidates
where rn = 1
order by similarity desc, duration_diff_ms, track_id
