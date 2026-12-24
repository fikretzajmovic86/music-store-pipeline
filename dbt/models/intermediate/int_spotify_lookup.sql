-- One row per (match_method, name_key, artist_key): the ONE Spotify track that
-- a Chinook track with this name and artist will be matched to.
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
--                                               1,417 normalized keys tie on 2.)
-- Duration is NOT used here: it stays independent evidence for the duration
-- gate in int_track_matched (design point 5). The price: a release that would
-- fit the Chinook duration can lose the choice ("On A Plain", "Paint It Black").
--
-- release_count keeps the number of candidates visible.
with keys as (
    select 'exact' as match_method, name_key_exact as name_key, artist_key,
           spotify_track_id, track_name, popularity, duration_ms, has_removed_suffix
    from {{ ref('int_spotify_track_artists') }}
    union all
    select 'normalized', name_key_normalized, artist_key,
           spotify_track_id, track_name, popularity, duration_ms, has_removed_suffix
    from {{ ref('int_spotify_track_artists') }}
),

ranked as (
    select
        *,
        row_number() over (
            partition by match_method, name_key, artist_key
            order by
                case when has_removed_suffix then 1 else 0 end,
                popularity desc,
                spotify_track_id
        ) as rn,
        count(*) over (partition by match_method, name_key, artist_key) as release_count
    from keys
    where name_key is not null
      and artist_key is not null
)

select
    match_method,
    name_key,
    artist_key,
    spotify_track_id,
    track_name,
    popularity,
    duration_ms,
    release_count
from ranked
where rn = 1
