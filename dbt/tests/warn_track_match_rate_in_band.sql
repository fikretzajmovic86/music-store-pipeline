-- Warning, not an error: flags a smaller drift of the match rates.
-- Today: 483 name matches, 363 accepted. A change of the macros or of the
-- Spotify file that moves them outside the band should be looked at.
-- Band: about 20% around today's values (name 390 to 580, accepted 290 to 440),
-- the same width as the first band (350 to 520 around 434, 260 to 400 around
-- 328). The first band was not widened when a rule change raised the numbers:
-- 363 sat 37 below its top, so the next small gain would have warned.
-- Move the band when a reviewed rule change moves the numbers, and say so in
-- docs/design.md. Not this test's job: a gate switched off (412 or 390
-- accepted, inside the band); the expression_is_true gate tests catch that.
{{ config(severity = 'warn') }}
with rates as (
    select
        sum(case when is_matched or rejected_reason is not null then 1 else 0 end)  as name_matched,
        sum(case when is_matched then 1 else 0 end)                                 as accepted
    from {{ ref('int_track_matched') }}
)
select *
from rates
where name_matched not between 390 and 580
   or accepted     not between 290 and 440
