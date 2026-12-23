-- One row per artist. Source: raw.Artist.
select
    cast(ArtistId as integer) as artist_id,
    Name                      as artist_name
from {{ source('raw', 'Artist') }}
