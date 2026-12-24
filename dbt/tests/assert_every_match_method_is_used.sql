-- Every match method must occur at least once in int_track_matched.
-- accepted_values only says that no OTHER value appears; it passes when a
-- value disappears. That happens when the method order is reversed: the
-- normalized key also matches every exact pair, so with normalized first,
-- exact vanishes completely (all 243 exact become normalized) and every other
-- test still passes. Returns each method that has no row.
with expected (match_method) as (
    values ('exact'), ('normalized')
)
select e.match_method
from expected as e
left join (
    select distinct match_method
    from {{ ref('int_track_matched') }}
    where match_method is not null
) as m
    on m.match_method = e.match_method
where m.match_method is null
