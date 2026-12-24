-- Warning, not an error: flags a smaller drift of the match rates.
-- Today: 434 name matches, 328 accepted. A change of the macros or of the
-- Spotify file that moves them outside the band should be looked at.
{{ config(severity = 'warn') }}
with rates as (
    select
        sum(case when is_matched or rejected_reason is not null then 1 else 0 end)  as name_matched,
        sum(case when is_matched then 1 else 0 end)                                 as accepted
    from {{ ref('int_track_matched') }}
)
select *
from rates
where name_matched not between 350 and 520
   or accepted     not between 260 and 400
