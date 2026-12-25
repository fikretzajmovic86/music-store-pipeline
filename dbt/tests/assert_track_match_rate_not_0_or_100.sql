-- Fails when the name match rate or the accepted rate of int_track_matched is
-- 0% or 100% (design: "Track matching", tests).
--   0%   a broken key: a macro returning NULL, a wrong column in the join
--   100% a broken join: Chinook has TV episodes, classical music and other
--        tracks that Spotify does not have, so a name match for every track
--        means the join condition no longer tells pairs apart.
-- Both rates, because the gates hide join errors: with constant keys every
-- track matches by name, but only 148 (4%) pass the duration gate (measured
-- before the unmatched-pairs review).
--   name match rate = is_matched or rejected_reason is not null  (today 483)
--   accepted rate   = is_matched                                 (today 363)
with rates as (
    select
        count(*)                                                                    as tracks,
        sum(case when is_matched or rejected_reason is not null then 1 else 0 end)  as name_matched,
        sum(case when is_matched then 1 else 0 end)                                 as accepted
    from {{ ref('int_track_matched') }}
)
select *
from rates
where name_matched = 0 or name_matched = tracks
   or accepted = 0     or accepted = tracks
