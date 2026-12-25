-- One row per (match_method, name_key, artist_key, is_live): the ONE Spotify
-- track that a Chinook track with this name and artist will be matched to,
-- once for a live recording and once for a studio one.
-- Design: docs/design.md, "Track matching", point 2, step 3.
--
-- Two methods, stacked with UNION ALL:
--   exact       name_key = lower + trim of the name
--   normalized  name_key = track_name_key() (point 1 of the design)
-- Rows whose key is NULL are left out: a NULL key can never join anyway.
--
-- Choice when several releases share a key (ROW_NUMBER, rn = 1):
--   1. without a removed version suffix first  (the original title, not "- Remaster")
--   2. higher popularity first
--   3. smaller spotify_track_id first          (ties never depend on luck:
--                                               1,417 normalized keys tied on 2
--                                               before is_live was in the grain.)
-- Duration is NOT used here: it stays independent evidence for the duration
-- gate in int_track_matched (design point 5). The price: a release that would
-- fit the Chinook duration can lose the choice ("Paint It Black"; "On A Plain"
-- was the second case until is_live became part of the grain, see below).
--
-- is_live is part of the grain: track_name_key takes a bare live marker out of
-- the key, so "Daughter - Remastered" (Vs.) and "Daughter - Live" share the key
-- "daughter". Without is_live in the partition only one survives, and the
-- studio track on Vs. lost its match to the more popular live one.
-- is_live = the album title OR the end of the track name says live; the same
-- rule as chinook_is_live in int_track_matched.
--
-- release_count keeps the number of candidates visible.
with artists as (
    select
        a.*,
        {{ is_live_text('s.album_name') }}
            or {{ track_name_is_live('s.track_name') }}   as is_live
    from {{ ref('int_spotify_track_artists') }} as a
    join {{ ref('int_spotify_tracks') }} as s on s.spotify_track_id = a.spotify_track_id
),

keys as (
    select 'exact' as match_method, name_key_exact as name_key, artist_key, is_live,
           spotify_track_id, track_name, popularity, duration_ms, has_removed_suffix
    from artists
    union all
    select 'normalized', name_key_normalized, artist_key, is_live,
           spotify_track_id, track_name, popularity, duration_ms, has_removed_suffix
    from artists
),

ranked as (
    select
        *,
        row_number() over (
            partition by match_method, name_key, artist_key, is_live
            order by
                case when has_removed_suffix then 1 else 0 end,
                popularity desc,
                spotify_track_id
        ) as rn,
        count(*) over (partition by match_method, name_key, artist_key, is_live) as release_count
    from keys
    where name_key is not null
      and artist_key is not null
)

select
    match_method,
    name_key,
    artist_key,
    is_live,
    spotify_track_id,
    track_name,
    popularity,
    duration_ms,
    release_count
from ranked
where rn = 1
