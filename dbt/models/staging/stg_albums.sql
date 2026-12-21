-- One row per album. Source: raw.Album.
select
    cast(AlbumId as integer)  as album_id,
    Title                     as album_title,
    cast(ArtistId as integer) as artist_id
from {{ source('raw', 'Album') }}
