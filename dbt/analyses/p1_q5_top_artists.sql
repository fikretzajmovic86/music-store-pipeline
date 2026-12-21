-- P1 question 5 again, over the marts: top 5 artists by revenue.
-- Grain of the result: one row = one artist (top 5).
--
-- Compared with P1 (sql/p1/05_top_artists.sql): 1 join instead of 3. In lines
-- it is not shorter, only because of the ROW_NUMBER wrapper below (see why);
-- the revenue part itself is 2 lines of joins instead of 4.
-- P1 walked InvoiceLine -> Track -> Album -> Artist. Here album and artist are
-- already flattened into dim_track, and the line amount (unit price x
-- quantity) is already computed in fct_invoice_line. No ROUND() either:
-- amount_usd is DECIMAL. The fan-out risk moved out of the query and into
-- tested models (unique track_id, equal_rowcount).
-- Note: artist = album artist ("Various Artists" for compilations), see dim_track.
-- Expected: Iron Maiden 138.60 at the top.


-- Top 5 with ROW_NUMBER instead of LIMIT: `dbt show` adds its own LIMIT to
-- the query, and LIMIT ... LIMIT is a syntax error. ROW_NUMBER is also
-- portable and makes the tie-breaker explicit.

with revenue as (
    select
        t.artist_id,
        t.artist_name,
        sum(f.amount_usd) as revenue_usd
    from {{ ref('fct_invoice_line') }} as f
    join {{ ref('dim_track') }} as t
        on f.track_id = t.track_id
    group by t.artist_id, t.artist_name    -- by id: two artists may share a name
),

ranked as (
    select
        artist_name,
        revenue_usd,
        row_number() over (order by revenue_usd desc, artist_name) as rank_no
    from revenue
)

select rank_no, artist_name, revenue_usd
from ranked
where rank_no <= 5
order by rank_no
