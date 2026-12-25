{#
  The live words, in ONE place. Plain text, a piece of a regex, used inside
  other macros' regexes, so the lists can never drift apart again.

  live_marker_words()  words that mark a live recording at the end of a track
                       name. track_name_key REMOVES them from the key, so every
                       one of them must also make track_name_is_live true:
                       is_live_text includes this list.
                       (Bug found in review: "en vivo" was removed from the key
                       but missing from is_live_text, so "Tren al Sur (En Vivo)"
                       counted as studio in 211 lookup rows.)
  live_album_words()   words that only mark a live release, never removed from
                       a key: "MTV Unplugged" is an album title, not a marker.

  Both are compared after lower + strip_accents ("Acústico" = "acustico").
#}
{% macro live_marker_words() %}{{ return('live|ao vivo|en vivo|acustico') }}{% endmacro %}

{% macro live_album_words() %}{{ return('unplugged|mtv') }}{% endmacro %}
