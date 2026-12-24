{#
  track_name_key(column): the normalized name key used to match Chinook tracks
  to Spotify tracks (docs/design.md, "Track matching", point 1). Called on BOTH
  sides, so the two keys can never drift apart.

  Order matters:
    1. 'º' and '°' to 'o'          neither sign is punctuation (rule 8 would miss them)
    2. lower + strip_accents        "Nao" = "Não"
    3. version suffix               see track_name_strip_suffix below.
                                    BEFORE punctuation: rule 8 would delete the " - "
                                    and the suffix could no longer be found.
    4. remove "(feat. ...)" / "[feat. ...]" / " - feat. ..."      ('g': can repeat)
    5. remove one digit in parentheses glued to the end: "Breakdown(2)"
                                    not "(2000)": a year stays
    6. remove a leading track number: "01 - Prowler"
    7. '&' to 'and'                 ('g')
    8. remove punctuation           ('g') [[:punct:]], NOT [^a-z0-9 ]: that would
                                    empty every non-Latin title
    9. collapse spaces, trim        ('g')
   10. NULLIF(..., '') LAST         '' = '' is TRUE in SQL, NULL never joins

  DuckDB's regexp_replace replaces only the FIRST match without the 'g' option.
  Rules 5 and 6 are anchored ($ or ^), so they match at most once anyway.

  Portability: strip_accents and the regex syntax are DuckDB. A Snowflake version
  (TRANSLATE with an accent map) goes into snowflake__track_name_key in P4.
#}
{% macro track_name_key(column) %}
    {{ return(adapter.dispatch('track_name_key')(column)) }}
{% endmacro %}

{% macro default__track_name_key(column) %}
nullif(
    trim(
    regexp_replace(
    regexp_replace(
    regexp_replace(
    regexp_replace(
    regexp_replace(
    regexp_replace(
        {{ track_name_strip_suffix("lower(strip_accents(translate(" ~ column ~ ", 'º°', 'oo')))") }},
        '\s*[\(\[]feat\..*?[\)\]]|\s+-\s+feat\..*$', '', 'g'),
        '\(\d\)$', ''),
        '^\d{1,2} - ', ''),
        '&', 'and', 'g'),
        '[[:punct:]]', '', 'g'),
        '\s+', ' ', 'g')
    ),
    '')
{% endmacro %}

{#
  track_name_strip_suffix(expr): rule 3. expr is already lower case, without accents.

  The suffix is the text after the LAST " - " ("Song - Part 2 - Remastered" keeps
  "song - part 2"). It is removed only when BOTH hold:
    a. it contains a word that names the same recording:
         remaster, remastered, mono, stereo
    b. it contains NO word that names another recording (they stay in the key):
         live, ao vivo, en vivo, session(s), edit, version, mix, remix, outtake,
         b-side, demo, acoustic, unplugged, instrumental
       "Ruby Tuesday - Live / Remastered 2009" has "remastered" but also "live":
       it is another recording, so the whole name stays.
  Precedence: "mono/stereo/remaster(ed) version" and "... mix" count as one
  same-recording phrase, so they are taken out of the suffix BEFORE check b.
  "Mono Version", "Stereo Mix" and "2021 Remastered Version" are removed;
  "Single Version", "Stereo Remix" and "2013 Mix" stay (another recording or mix).

  RE2 (DuckDB's regex engine) has no lookahead, so "remove unless it contains"
  is a CASE WHEN with regexp_matches instead of a single regexp_replace.
#}
{% macro track_name_strip_suffix(expr) %}
{%- set suffix = "regexp_extract(" ~ expr ~ ", '^(.*) - (.*)$', 2)" -%}
case
    when regexp_matches({{ suffix }}, '\b(remaster|remastered|mono|stereo)\b')
     and not regexp_matches(
            regexp_replace({{ suffix }}, '\b(mono|stereo|remaster|remastered) (version|mix)\b', '', 'g'),
            '\b(live|ao vivo|en vivo|sessions?|edit|version|mix|remix|outtake|b-side|demo|acoustic|unplugged|instrumental)\b')
    then regexp_extract({{ expr }}, '^(.*) - (.*)$', 1)
    else {{ expr }}
end
{%- endmacro %}

{#
  track_name_has_removed_suffix(column): true when rule 3 removes a version
  suffix ("Black Dog - Remaster"). Used by int_spotify_lookup to put the
  original title before its remasters. Same base expression as
  track_name_key, so the flag and the key can never disagree.
#}
{% macro track_name_has_removed_suffix(column) %}
{%- set base = "lower(strip_accents(translate(" ~ column ~ ", 'º°', 'oo')))" -%}
coalesce({{ track_name_strip_suffix(base) }} <> {{ base }}, false)
{%- endmacro %}
