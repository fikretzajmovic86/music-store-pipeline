-- One row per track. Source: raw.Track.
-- Money: DECIMAL(10,2), prices are in USD with 2 decimals (0.99, 1.99).
select
    cast(TrackId as integer)            as track_id,
    Name                                as track_name,
    cast(AlbumId as integer)            as album_id,
    cast(MediaTypeId as integer)        as media_type_id,
    cast(GenreId as integer)            as genre_id,
    Composer                            as composer,
    cast(Milliseconds as integer)       as milliseconds,
    cast(Bytes as bigint)               as bytes,
    cast(UnitPrice as decimal(10, 2))   as unit_price_usd
from {{ source('raw', 'Track') }}
