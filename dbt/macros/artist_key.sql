{#
  artist_key(column): the artist part of the match key. Only lower + trim
  (docs/design.md, "Track matching", point 1): artist names are compared as
  they are, after Spotify's artists column is split on ';'.
  NULLIF last, for the same reason as in track_name_key.
#}
{% macro artist_key(column) %}
    {{ return(adapter.dispatch('artist_key')(column)) }}
{% endmacro %}

{% macro default__artist_key(column) %}
nullif(lower(trim({{ column }})), '')
{% endmacro %}
