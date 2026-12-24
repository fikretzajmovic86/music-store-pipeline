-- Checks the macro track_name_key on the pairs from docs/design.md
-- ("Track matching", point 1). Run from dbt/:
--   dbt show --select check_name_keys --limit 20
-- ok must be true on every row.
--   expected = 'same'      both names give the same key
--   expected = 'different' the names must stay apart (another recording)
--   expected = 'key'       one name, its key must equal expected_key (NULL for '"?"')
with cases (case_no, name_a, name_b, expected, expected_key) as (
    values
    ( 1, 'Us And Them',                'Us and Them',                           'same',      null),
    ( 2, 'Stairway To Heaven',         'Stairway to Heaven - Remaster',         'same',      null),
    ( 3, 'Dazed And Confused',         'Dazed and Confused - 1990 Remaster',    'same',      null),
    ( 4, 'Rock & Roll',                'Rock and Roll - Remaster',              'same',      null),
    ( 5, 'Communication Breakdown(2)', 'Communication Breakdown',               'same',      null),
    ( 6, 'Smells Like Teen Spirit',    'Smells Like Teen Spirit - Remastered 2021', 'same',  null),
    ( 7, '1º De Julho',                '1° De Julho',                           'same',      null),
    ( 8, '01 - Prowler',               'Prowler',                               'same',      null),
    ( 9, 'Smooth',                     'Smooth (feat. Rob Thomas)',             'same',      null),
    (10, 'O Amor Nao Sabe Esperar',    'O Amor Não Sabe Esperar',               'same',      null),
    (11, 'Play With Fire',             'Play With Fire - Mono Version',         'same',      null),
    (12, 'Pais E Filhos',              'Pais e Filhos - Ao Vivo',               'different', null),
    (13, 'Been A Son',                 'Been A Son - BBC Mark Goodier Session', 'different', null),
    (14, 'The Seeker',                 'The Seeker - Edit',                     'different', null),
    (20, 'Ruby Tuesday',               'Ruby Tuesday - Live / Remastered 2009', 'different', null),
    (21, 'Move It',                    'Move It - Live; 1998 Remaster',         'different', null),
    (22, 'Nightwish',                  'Nightwish - Demo, Remastered',          'different', null),
    (23, 'My Generation',              'My Generation - Stereo Mix',            'same',      null),
    (24, 'Paint It Black',             'Paint It Black - Mono Version',         'same',      null),
    (25, 'Wild World',                 'Wild World - 2009 Remastered Version',  'same',      null),
    (26, 'Big in Japan',               'Big in Japan - Single Version; 2019 Remaster', 'different', null),
    (27, 'Irgendwann irgendwo irgendwie - seh''n wir uns wieder', 'Irgendwann irgendwo irgendwie - seh''n wir uns wieder - Remastered 2017', 'same', null),
    (15, 'Olodum - Alegria Geral',     null,                                    'key',       'olodum alegria geral'),
    (16, 'Mensagen De Amor (2000)',    null,                                    'key',       'mensagen de amor 2000'),
    (17, 'Show Me How to Live',        null,                                    'key',       'show me how to live'),
    (18, '"?"',                        null,                                    'key',       null),
    -- strip_accents also removes the Japanese voicing marks: が becomes か.
    -- The key stays non-empty (that is what this case checks), but two titles
    -- that differ only by such a mark would get the same key.
    (19, 'ながれ星',                    null,                                    'key',       'なかれ星')
),

keys as (
    select
        case_no, name_a, name_b, expected, expected_key,
        {{ track_name_key('name_a') }} as key_a,
        {{ track_name_key('name_b') }} as key_b
    from cases
)

select
    case_no,
    expected,
    case expected
        when 'same'      then key_a = key_b
        when 'different' then key_a <> key_b
        when 'key'       then coalesce(key_a = expected_key, key_a is null and expected_key is null)
    end as ok,
    key_a,
    key_b,
    name_a,
    name_b
from keys
order by case_no
