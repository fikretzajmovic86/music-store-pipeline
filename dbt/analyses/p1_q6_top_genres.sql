-- P1 question 6 again, over the marts: top 5 genres by revenue.
-- Grain of the result: one row = one genre (top 5).
--
-- Compared with P1 (sql/p1/06_top_genres.sql): 1 join instead of 2. In lines
-- it is not shorter, only because of the ROW_NUMBER wrapper below (see why).
-- P1 walked InvoiceLine -> Track -> Genre. Here the genre is already in
-- dim_track and the line amount is already in fct_invoice_line. No ROUND():
-- amount_usd is DECIMAL. Same query shape as question 5: only the attribute
-- in GROUP BY changes, which is the point of a star schema.
-- Expected: Rock 826.65 at the top.


-- Top 5 with ROW_NUMBER instead of LIMIT: `dbt show` adds its own LIMIT to
-- the query, and LIMIT ... LIMIT is a syntax error. ROW_NUMBER is also
-- portable and makes the tie-breaker explicit.

with revenue as (
    select
        t.genre_id,
        t.genre_name,
        sum(f.amount_usd) as revenue_usd
    from {{ ref('fct_invoice_line') }} as f
    join {{ ref('dim_track') }} as t
        on f.track_id = t.track_id
    group by t.genre_id, t.genre_name
),

ranked as (
    select
        genre_name,
        revenue_usd,
        row_number() over (order by revenue_usd desc, genre_name) as rank_no
    from revenue
)

select rank_no, genre_name, revenue_usd
from ranked
where rank_no <= 5
order by rank_no
