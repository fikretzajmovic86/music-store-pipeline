-- Checks the macro track_name_key on the pairs from docs/design.md
-- ("Track matching", point 1). Run from dbt/:
--   dbt show --select check_name_keys --limit 20
-- ok must be true on every row.
--   expected = 'same'      both names give the same key
--   expected = 'different' the names must stay apart (another recording)
--   expected = 'key'       one name, its key must equal expected_key (NULL for '"?"')
--   live_a / live_b        when not NULL, track_name_is_live of that name must
--                          equal it. A live marker at the end ("- Ao Vivo",
--                          "(Live)") is taken out of the key and kept in this
--                          flag instead, so gate 2 still keeps live and studio apart.
with cases (case_no, name_a, name_b, expected, expected_key, live_a, live_b) as (
    values
    ( 1, 'Us And Them',                'Us and Them',                           'same',      null, null, null),
    ( 2, 'Stairway To Heaven',         'Stairway to Heaven - Remaster',         'same',      null, null, null),
    ( 3, 'Dazed And Confused',         'Dazed and Confused - 1990 Remaster',    'same',      null, null, null),
    ( 4, 'Rock & Roll',                'Rock and Roll - Remaster',              'same',      null, null, null),
    ( 5, 'Communication Breakdown(2)', 'Communication Breakdown',               'same',      null, null, null),
    ( 6, 'Smells Like Teen Spirit',    'Smells Like Teen Spirit - Remastered 2021', 'same',  null, null, null),
    ( 7, '1º De Julho',                '1° De Julho',                           'same',      null, null, null),
    ( 8, '01 - Prowler',               'Prowler',                               'same',      null, null, null),
    ( 9, 'Smooth',                     'Smooth (feat. Rob Thomas)',             'same',      null, null, null),
    (10, 'O Amor Nao Sabe Esperar',    'O Amor Não Sabe Esperar',               'same',      null, null, null),
    (11, 'Play With Fire',             'Play With Fire - Mono Version',         'same',      null, null, null),
    -- 12 was 'different' (the key kept "ao vivo"). Since the live marker review
    -- the key is the same and the difference is in the live flag.
    (12, 'Pais E Filhos',              'Pais e Filhos - Ao Vivo',               'same',      null, false, true),
    (13, 'Been A Son',                 'Been A Son - BBC Mark Goodier Session', 'different', null, null, null),
    (14, 'The Seeker',                 'The Seeker - Edit',                     'different', null, null, null),
    (20, 'Ruby Tuesday',               'Ruby Tuesday - Live / Remastered 2009', 'different', null, null, null),
    (21, 'Move It',                    'Move It - Live; 1998 Remaster',         'different', null, null, null),
    (22, 'Nightwish',                  'Nightwish - Demo, Remastered',          'different', null, null, null),
    (23, 'My Generation',              'My Generation - Stereo Mix',            'same',      null, null, null),
    (24, 'Paint It Black',             'Paint It Black - Mono Version',         'same',      null, null, null),
    (25, 'Wild World',                 'Wild World - 2009 Remastered Version',  'same',      null, null, null),
    (26, 'Big in Japan',               'Big in Japan - Single Version; 2019 Remaster', 'different', null, null, null),
    (27, 'Irgendwann irgendwo irgendwie - seh''n wir uns wieder', 'Irgendwann irgendwo irgendwie - seh''n wir uns wieder - Remastered 2017', 'same', null, null, null),
    -- Unmatched pairs review (design: "Track matching", review of unmatched pairs).
    -- Live marker at the end: out of the key, into the live flag.
    (28, 'Sem Essa de Malandro Agulha', 'Sem Essa De Malandro Agulha - Ao Vivo', 'same',     null, false, true),
    (29, 'A Sombra Da Maldade',        'A Sombra Da Maldade (Ao Vivo)',         'same',      null, false, true),
    (30, 'A Novidade (Live)',          'A novidade - Ao vivo',                  'same',      null, true,  true),
    (31, 'Rock Das Aranhas (Ao Vivo) (Live)', null,                             'key',       'rock das aranhas', true, null),
    (32, 'Live And Let Die',           'Show Me How to Live',                   'different', null, false, false),
    (33, 'Gostava Tanto De Você',      'Gostava Tanto de Você (Ao Vivo II)',    'different', null, false, true),
    -- Every marker the key removes must also make the name live: "en vivo"
    -- was removed from the key but missing from is_live_text, so this Spanish
    -- live recording counted as studio (211 lookup rows).
    (44, 'Tren al Sur',                'Tren al Sur (En Vivo)',                 'same',      null, false, true),
    -- A dash or slash between two words is a space, not nothing.
    (34, 'Trac Trac',                  'Trac-Trac',                             'same',      null, null, null),
    (35, 'Meu Bem Querer',             'Meu Bem-Querer',                        'same',      null, null, null),
    (36, 'Feirinha da Pavuna/Luz do Repente', 'Feirinha Da Pavuna / Luz Do Repente', 'same', null, null, null),
    (37, 'Can''t Stop Loving You',     'Cant Stop Loving You',                  'same',      null, null, null),
    -- A version suffix in brackets, with a dash inside it.
    (38, 'Big City Nights',            'Big City Nights (2015 - Remaster)',     'same',      null, null, null),
    (39, 'Dr. Feelgood',               'Dr. Feelgood (2021- Remaster)',         'same',      null, null, null),
    (40, 'Big City Nights',            'Big City Nights (Live / 2015 Remaster)', 'different', null, false, true),
    -- feat. comes off BEFORE the suffix rule, so the suffix is at the end again.
    (41, 'Stand By Me',                'Stand By Me - Remastered (feat. X)',    'same',      null, null, null),
    -- Very similar names that are another song: similarity alone is not enough.
    (42, 'O Que Será (À Flor Da Terra)', 'O Que Será (A Flor Da Pele)',         'different', null, null, null),
    (43, 'The Prisoner',               'The Trooper - 2015 Remaster',           'different', null, null, null),
    (15, 'Olodum - Alegria Geral',     null,                                    'key',       'olodum alegria geral', null, null),
    (16, 'Mensagen De Amor (2000)',    null,                                    'key',       'mensagen de amor 2000', null, null),
    (17, 'Show Me How to Live',        null,                                    'key',       'show me how to live', null, null),
    (18, '"?"',                        null,                                    'key',       null, null, null),
    -- strip_accents also removes the Japanese voicing marks: が becomes か.
    -- The key stays non-empty (that is what this case checks), but two titles
    -- that differ only by such a mark would get the same key.
    (19, 'ながれ星',                    null,                                    'key',       'なかれ星', null, null)
),

keys as (
    select
        case_no, name_a, name_b, expected, expected_key, live_a, live_b,
        {{ track_name_key('name_a') }} as key_a,
        {{ track_name_key('name_b') }} as key_b,
        {{ track_name_is_live('name_a') }} as is_live_a,
        {{ track_name_is_live('name_b') }} as is_live_b
    from cases
)

select
    case_no,
    expected,
    case expected
        when 'same'      then key_a = key_b
        when 'different' then key_a <> key_b
        when 'key'       then coalesce(key_a = expected_key, key_a is null and expected_key is null)
    end
    and (live_a is null or is_live_a = live_a)
    and (live_b is null or is_live_b = live_b) as ok,
    key_a,
    key_b,
    is_live_a,
    is_live_b,
    name_a,
    name_b
from keys
order by case_no
