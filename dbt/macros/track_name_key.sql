{#
  track_name_key(column): the normalized name key used to match Chinook tracks
  to Spotify tracks (docs/design.md, "Track matching", point 1). Called on BOTH
  sides, so the two keys can never drift apart.

  Order matters:
    1. 'º' and '°' to 'o'          neither sign is punctuation (rule 9 would miss them)
    2. lower + strip_accents        "Nao" = "Não"
    3. remove "(feat. ...)" / "[feat. ...]" / " - feat. ..."      ('g': can repeat)
                                    BEFORE rule 4, so "Song (feat. X) - Remastered"
                                    ends in the version suffix
    4. version suffix               see track_name_strip_suffix below.
                                    BEFORE punctuation: rule 9 would delete the " - "
                                    and the suffix could no longer be found.
    5. live marker at the end       " - Ao Vivo", "(Live)", "(En Vivo)" ... (can
                                    repeat: "(Ao Vivo) (Live)"). The words are
                                    live_marker_words() in macros/live_words.sql,
                                    the list is_live_text uses. Taken out of the key
                                    ONLY because track_name_is_live keeps it as a
                                    flag and gate 2 compares that flag. Only a bare
                                    marker: "(Ao Vivo II)", "- Live in Wacken 2017"
                                    stay in the key.
    6. remove one digit in parentheses glued to the end: "Breakdown(2)"
                                    not "(2000)": a year stays
    7. remove a leading track number: "01 - Prowler"
    8. '&' to 'and'                 ('g')
    9. punctuation                  apostrophes are deleted ("Can't" = "Cant"), every
                                    other sign becomes a SPACE ("Trac-Trac" =
                                    "Trac Trac", "Pavuna/Luz" = "Pavuna / Luz").
                                    [[:punct:]], NOT [^a-z0-9 ]: that would empty
                                    every non-Latin title
   10. collapse spaces, trim        ('g')
   11. NULLIF(..., '') LAST         '' = '' is TRUE in SQL, NULL never joins

  DuckDB's regexp_replace replaces only the FIRST match without the 'g' option.
  Rules 5, 6 and 7 are anchored ($ or ^), so they match at most once anyway.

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
    regexp_replace(
        {{ track_name_strip_suffix(track_name_base(column)) }},
        '(\s*[\(\[]({{ live_marker_words() }})[\)\]]|\s+-\s+({{ live_marker_words() }}))+$', ''),
        '\(\d\)$', ''),
        '^\d{1,2} - ', ''),
        '&', 'and', 'g'),
        '[''’`]', '', 'g'),
        '[[:punct:]]', ' ', 'g'),
        '\s+', ' ', 'g')
    ),
    '')
{% endmacro %}

{#
  track_name_base(column): rules 1 to 3, shared by track_name_key and
  track_name_has_removed_suffix, so the key and the flag start from the same text.
#}
{% macro track_name_base(column) -%}
regexp_replace(
    lower(strip_accents(translate({{ column }}, 'º°', 'oo'))),
    '\s*[\(\[]feat\..*?[\)\]]|\s+-\s+feat\..*$', '', 'g')
{%- endmacro %}

{#
  track_name_strip_suffix(expr): rule 4. expr is already lower case, without accents.

  The suffix is EITHER the last group in brackets at the end of the name
  ("Big City Nights (2015 - Remaster)") OR the text after the LAST " - "
  that has no brackets in it ("Song - Part 2 - Remastered" keeps "song - part 2").
  Brackets come first: the " - " inside "(2015 - Remaster)" is not a suffix
  separator, and cutting there left "big city nights (2015".
  The suffix is removed only when BOTH hold:
    a. it contains a word that names the same recording:
         remaster, remastered, mono, stereo
    b. it contains NO word that names another recording (they stay in the key):
         the live words of macros/live_words.sql (live, ao vivo, en vivo,
         acustico, unplugged, mtv), session(s), edit, version, mix, remix,
         outtake, b-side, demo, acoustic, instrumental
       "Ruby Tuesday - Live / Remastered 2009" has "remastered" but also "live":
       it is another recording, so the whole name stays.
  Precedence: "mono/stereo/remaster(ed) version" and "... mix" count as one
  same-recording phrase, so they are taken out of the suffix BEFORE check b.
  "Mono Version", "Stereo Mix" and "2021 Remastered Version" are removed;
  "Single Version", "Stereo Remix" and "2013 Mix" stay (another recording or mix).

  RE2 (DuckDB's regex engine) has no lookahead, so "remove unless it contains"
  is a CASE WHEN with regexp_matches instead of a single regexp_replace.
#}
{% macro track_name_is_version_suffix(suffix) -%}
(
    regexp_matches({{ suffix }}, '\b(remaster|remastered|mono|stereo)\b')
    and not regexp_matches(
        regexp_replace({{ suffix }}, '\b(mono|stereo|remaster|remastered) (version|mix)\b', '', 'g'),
        '\b({{ live_marker_words() }}|{{ live_album_words() }}|sessions?|edit|version|mix|remix|outtake|b-side|demo|acoustic|instrumental)\b')
)
{%- endmacro %}

{% macro track_name_strip_suffix(expr) %}
{%- set bracket_re = "'^(.*?)\\s*[\\(\\[]([^\\(\\)\\[\\]]*)[\\)\\]]$'" -%}
{%- set dash_re = "'^(.*) - ([^\\(\\)\\[\\]]*)$'" -%}
case
    when {{ track_name_is_version_suffix("regexp_extract(" ~ expr ~ ", " ~ bracket_re ~ ", 2)") }}
    then regexp_extract({{ expr }}, {{ bracket_re }}, 1)
    when {{ track_name_is_version_suffix("regexp_extract(" ~ expr ~ ", " ~ dash_re ~ ", 2)") }}
    then regexp_extract({{ expr }}, {{ dash_re }}, 1)
    else {{ expr }}
end
{%- endmacro %}

{#
  track_name_has_removed_suffix(column): true when rule 4 removes a version
  suffix ("Black Dog - Remaster"). Used by int_spotify_lookup to put the
  original title before its remasters. Same base expression as
  track_name_key, so the flag and the key can never disagree.
#}
{% macro track_name_has_removed_suffix(column) %}
{%- set base = track_name_base(column) -%}
coalesce({{ track_name_strip_suffix(base) }} <> {{ base }}, false)
{%- endmacro %}
