{#
  is_live_text(expr): true when the text names a live release
  (docs/design.md, "Track matching", point 5, gate 2).
  Used on BOTH sides, so the word list is in one place:
    Chinook  album title
    Spotify  album title, and the " - ..." part of the track name
  Whole words only (\b), after lower + strip_accents: "Acústico" = "acustico".
  On the Spotify track name it is called on the suffix only, so
  "Live And Let Die" is not live.
  Known limit: a live album without one of these words in its title
  (Iron Maiden "A Real Dead One") is not detected.
#}
{% macro is_live_text(expr) %}
    {{ return(adapter.dispatch('is_live_text')(expr)) }}
{% endmacro %}

{% macro default__is_live_text(expr) %}
coalesce(regexp_matches(lower(strip_accents({{ expr }})), '\b(live|ao vivo|unplugged|acustico|mtv)\b'), false)
{% endmacro %}
