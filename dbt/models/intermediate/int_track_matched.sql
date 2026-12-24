-- One row per Chinook track (3,503): its Spotify match, or why there is none.
-- Design: docs/design.md, "Track matching", points 3 and 5.
--
-- Chinook side: built from staging (stg_tracks -> stg_albums -> stg_artists),
-- not from dim_track: an intermediate model must not depend on a mart. Its
-- keys come from the SAME macros as the Spotify side (track_name_key,
-- artist_key), so the two keys cannot drift apart.
--
-- Steps:
--   1. name match: a candidate with the same live flag as the Chinook track
--      first (int_spotify_lookup keeps one live and one studio candidate per
--      key), then exact key (method_rank 1) before normalized key (2).
--      ROW_NUMBER keeps one candidate per Chinook track.
--   2. gate 1, duration: |chinook ms - spotify ms| > 10,000  -> 'duration'
--   3. gate 2, live on one side only                         -> 'live_mismatch'
--      live = the album title OR the end of the track name says live, the same
--      rule on both sides. The name part matters: track_name_key takes a bare
--      live marker ("- Ao Vivo", "(Live)") out of the key, so the flag is the
--      only place where that marker still counts.
--      (duration is checked first; if both fail, 'duration' is recorded)
--   4. is_matched = a name match that passed both gates. match_method is set
--      only then; a rejected match keeps spotify_track_id, duration_diff_ms and
--      rejected_reason, so every rejection stays visible.
-- Name match rate = is_matched OR rejected_reason IS NOT NULL (the rate before
-- the gates); accepted rate = is_matched. Both are tested (design point 5).
with chinook as (
    select
        t.track_id,
        t.track_name,
        t.milliseconds,
        al.album_title,
        ar.artist_name,
        {{ artist_key('ar.artist_name') }}           as artist_key,
        nullif(lower(trim(t.track_name)), '')        as name_key_exact,
        {{ track_name_key('t.track_name') }}         as name_key_normalized,
        {{ is_live_text('al.album_title') }}
            or {{ track_name_is_live('t.track_name') }}   as chinook_is_live
    from {{ ref('stg_tracks') }} as t
    join {{ ref('stg_albums') }} as al on al.album_id = t.album_id
    join {{ ref('stg_artists') }} as ar on ar.artist_id = al.artist_id
),

lookup as (
    select
        l.match_method,
        l.name_key,
        l.artist_key,
        l.spotify_track_id,
        l.duration_ms,
        l.is_live                                    as spotify_is_live
    from {{ ref('int_spotify_lookup') }} as l
),

name_matches as (
    select c.track_id, c.chinook_is_live, 1 as method_rank, l.*
    from chinook as c
    join lookup as l
        on l.match_method = 'exact'
       and l.name_key = c.name_key_exact
       and l.artist_key = c.artist_key
    union all
    select c.track_id, c.chinook_is_live, 2 as method_rank, l.*
    from chinook as c
    join lookup as l
        on l.match_method = 'normalized'
       and l.name_key = c.name_key_normalized
       and l.artist_key = c.artist_key
),

best_name_match as (
    select *
    from (
        select
            *,
            row_number() over (
                partition by track_id
                order by
                    case when spotify_is_live = chinook_is_live then 0 else 1 end,
                    method_rank
            ) as rn
        from name_matches
    ) as ranked
    where rn = 1
),

gated as (
    select
        c.track_id,
        c.name_key_normalized,
        c.chinook_is_live,
        m.match_method                               as name_match_method,
        m.spotify_track_id,
        m.spotify_is_live,
        abs(c.milliseconds - m.duration_ms)          as duration_diff_ms,
        case
            when m.spotify_track_id is null                       then null
            when abs(c.milliseconds - m.duration_ms) > 10000      then 'duration'
            when c.chinook_is_live <> m.spotify_is_live           then 'live_mismatch'
        end                                          as rejected_reason
    from chinook as c
    left join best_name_match as m on m.track_id = c.track_id
)

select
    track_id,
    spotify_track_id,
    spotify_track_id is not null and rejected_reason is null      as is_matched,
    case
        when spotify_track_id is not null and rejected_reason is null
        then name_match_method
    end                                                          as match_method,
    duration_diff_ms,
    rejected_reason,
    chinook_is_live,
    spotify_is_live,
    name_key_normalized
from gated
