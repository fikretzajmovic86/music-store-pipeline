-- int_spotify_tracks takes MIN() of every descriptive column per
-- spotify_track_id, which is only right if they are identical within the id.
-- Today they are (checked: 0 differences); this test keeps it so.
-- Returns the ids where any descriptive column has more than one value.
-- NULL counts as a value (coalesce), so "NULL on one row, a name on another"
-- is caught too. popularity and genre are left out on purpose: they differ.
select spotify_track_id
from {{ ref('stg_spotify_tracks') }}
group by spotify_track_id
having
       count(distinct coalesce(artists, '<null>'))                              > 1
    or count(distinct coalesce(album_name, '<null>'))                           > 1
    or count(distinct coalesce(track_name, '<null>'))                           > 1
    or count(distinct coalesce(cast(duration_ms as varchar), '<null>'))         > 1
    or count(distinct coalesce(cast(is_explicit as varchar), '<null>'))         > 1
    or count(distinct coalesce(cast(danceability as varchar), '<null>'))        > 1
    or count(distinct coalesce(cast(energy as varchar), '<null>'))              > 1
    or count(distinct coalesce(cast(musical_key as varchar), '<null>'))         > 1
    or count(distinct coalesce(cast(loudness_db as varchar), '<null>'))         > 1
    or count(distinct coalesce(cast(musical_mode as varchar), '<null>'))        > 1
    or count(distinct coalesce(cast(speechiness as varchar), '<null>'))         > 1
    or count(distinct coalesce(cast(acousticness as varchar), '<null>'))        > 1
    or count(distinct coalesce(cast(instrumentalness as varchar), '<null>'))    > 1
    or count(distinct coalesce(cast(liveness as varchar), '<null>'))            > 1
    or count(distinct coalesce(cast(valence as varchar), '<null>'))             > 1
    or count(distinct coalesce(cast(tempo_bpm as varchar), '<null>'))           > 1
    or count(distinct coalesce(cast(time_signature as varchar), '<null>'))      > 1
