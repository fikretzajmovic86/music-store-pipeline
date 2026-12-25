{#
  is_live_text(expr): true when the text names a live release
  (docs/design.md, "Track matching", point 5, gate 2).
  The words come from macros/live_words.sql (live_marker_words and
  live_album_words), the same list track_name_key uses.
  Used on BOTH sides:
    Chinook  album title
    Spotify  album title, and the " - ..." part of the track name
  Whole words only (\b), after lower + strip_accents: "Acústico" = "acustico".
  On the Spotify track name it is called on the suffix only, so
  "Live And Let Die" is not live.
  Known limit: a live album without one of these words in its title
  (Iron Maiden "A Real Dead One", "Rock In Rio": at least 4 accepted pairs)
  is not detected.
#}
{% macro is_live_text(expr) %}
    {{ return(adapter.dispatch('is_live_text')(expr)) }}
{% endmacro %}

{% macro default__is_live_text(expr) %}
coalesce(regexp_matches(lower(strip_accents({{ expr }})), '\b({{ live_marker_words() }}|{{ live_album_words() }})\b'), false)
{% endmacro %}

{#
  track_name_is_live(column): true when the END of a track name says live:
  the text after the last " - " ("Pais e Filhos - Ao Vivo") or the last group
  in brackets ("A Sombra Da Maldade (Ao Vivo)", "Estrela (Live)").
  Only the end, so "Live And Let Die" and "Show Me How to Live" are not live.
  Used on BOTH sides (int_track_matched), next to is_live_text on the album.
  track_name_key takes a bare live marker out of the key; this flag keeps it,
  so gate 2 still keeps a live and a studio recording apart.
#}
{% macro track_name_is_live(column) %}
(
    {{ is_live_text("regexp_extract(" ~ column ~ ", ' - (.*)$', 1)") }}
    or {{ is_live_text("regexp_extract(" ~ column ~ ", '[\\(\\[]([^\\(\\)\\[\\]]*)[\\)\\]]\\s*$', 1)") }}
)
{%- endmacro %}
