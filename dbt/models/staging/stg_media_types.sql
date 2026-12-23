-- One row per media type. Source: raw.MediaType.
select
    cast(MediaTypeId as integer) as media_type_id,
    Name                         as media_type_name
from {{ source('raw', 'MediaType') }}
