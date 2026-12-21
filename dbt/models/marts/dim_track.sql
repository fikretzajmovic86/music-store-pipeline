-- One row per track (3,503), with album, artist, genre and media type
-- flattened into it (star schema, not snowflake).
--
-- Joins: every join goes to the "one" side of a many-to-one relation
-- (a track has one album, one genre, one media type; an album has one artist),
-- so the number of rows must stay 3,503. That is proven by tests, not assumed
-- (see _marts.yml): unique track_id catches a join that duplicates a track,
-- equal_rowcount against stg_tracks catches a track that disappears.
--
-- LEFT JOIN on purpose: today no foreign key is NULL or dangling (profiling,
-- P1), but the model should not depend on that. With an inner JOIN a track
-- without a matching album or genre would vanish silently, and its sales
-- would vanish from every report by genre or artist. With LEFT JOIN the track
-- stays and the missing attribute is NULL, which the not_null tests report.
--
-- Key: the natural track_id. dim_track keeps no history (a track's attributes
-- are overwritten, type 1), so a surrogate key would add nothing.

with tracks as (
    select * from {{ ref('stg_tracks') }}
),

albums as (
    select * from {{ ref('stg_albums') }}
),

artists as (
    select * from {{ ref('stg_artists') }}
),

genres as (
    select * from {{ ref('stg_genres') }}
),

media_types as (
    select * from {{ ref('stg_media_types') }}
)

select
    t.track_id,
    t.track_name,
    t.composer,
    t.milliseconds,
    t.bytes,
    t.unit_price_usd,
    t.album_id,
    al.album_title,
    al.artist_id,
    ar.artist_name,
    t.genre_id,
    g.genre_name,
    t.media_type_id,
    mt.media_type_name
from tracks as t
left join albums as al
    on t.album_id = al.album_id
left join artists as ar
    on al.artist_id = ar.artist_id
left join genres as g
    on t.genre_id = g.genre_id
left join media_types as mt
    on t.media_type_id = mt.media_type_id
