-- One row per Chinook track (3,503): its Spotify match, or why there is none.
-- Design: docs/design.md, "Track matching", points 3 and 5.
--
-- Chinook side: built from staging (stg_tracks -> stg_albums -> stg_artists),
-- not from dim_track: an intermediate model must not depend on a mart. Its
-- keys come from the SAME macros as the Spotify side (track_name_key,
-- artist_key), so the two keys cannot drift apart.
--
-- Steps:
--   1. name match: exact key first (method_rank 1), normalized key second (2);
--      ROW_NUMBER keeps the strictest method per Chinook track.
--   2. gate 1, duration: |chinook ms - spotify ms| > 10,000  -> 'duration'
--   3. gate 2, live on one side only                         -> 'live_mismatch'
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
        {{ is_live_text('al.album_title') }}         as chinook_is_live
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
        s.album_name                                 as spotify_album_name,
        {{ is_live_text('s.album_name') }}
            or {{ is_live_text("regexp_extract(s.track_name, ' - (.*)$', 1)") }}
                                                     as spotify_is_live
    from {{ ref('int_spotify_lookup') }} as l
    join {{ ref('int_spotify_tracks') }} as s on s.spotify_track_id = l.spotify_track_id
),

name_matches as (
    select c.track_id, 1 as method_rank, l.*
    from chinook as c
    join lookup as l
        on l.match_method = 'exact'
       and l.name_key = c.name_key_exact
       and l.artist_key = c.artist_key
    union all
    select c.track_id, 2 as method_rank, l.*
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
            row_number() over (partition by track_id order by method_rank) as rn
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
