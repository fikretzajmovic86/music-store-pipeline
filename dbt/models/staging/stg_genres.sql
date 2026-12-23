-- One row per genre. Source: raw.Genre.
select
    cast(GenreId as integer) as genre_id,
    Name                     as genre_name
from {{ source('raw', 'Genre') }}
