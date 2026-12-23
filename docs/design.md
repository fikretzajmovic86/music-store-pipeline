# Music store star schema: design

Written before any dbt code (P3 part A, step 1), and before looking at the target design in the plan. Updated at the P3 merge where the code differs: see "Design vs implementation".

## Questions the model must answer

1. Revenue per month, in USD and in EUR.
2. Average invoice value per country.
3. Revenue per genre and per artist.
4. Revenue per customer country at the time of sale.

## Fact tables

Two facts, because the questions need two different grains.

| Fact | Grain (one row per ...) | Rows | Measures | Keys | Answers |
|---|---|---|---|---|---|
| `fct_invoice` | one invoice | 412 | `total_usd`, `total_eur`, `usd_per_eur`, `rate_date`, `line_count`, `distinct_track_count` | `invoice_id` (degenerate), `customer_id`, `invoice_date`, `billing_country` (degenerate) | 1, 2, 4 |
| `fct_invoice_line` | one invoice line (one track on one invoice) | 2,240 | `unit_price_usd`, `quantity`, `amount_usd` | `invoice_line_id`, `invoice_id` (degenerate), `track_id`, `customer_id`, `invoice_date` | 3 |

Extra columns on `fct_invoice`:
- `rate_date`: the date of the rate that was actually used. It makes the as-of rule visible and testable: the plan expects 122 invoices where `rate_date <> invoice_date` (checked against the calendar: 122 invoices fall on a weekend or an ECB/TARGET holiday).
- `line_count` and `distinct_track_count`: number of lines and of different tracks on the invoice. Today they are equal on all 412 invoices (no track twice on one invoice); invoices have 1, 2, 4, 6, 9 or 14 lines.
- `billing_country`: the country written on the invoice (see question 4).

Why two and not one:
- Question 2 is about invoices: `AVG(total)` must be over 412 invoices. On the line grain, an average over lines is the average line, not the average invoice.
- Question 3 is about tracks: genre and artist belong to the track, so the revenue has to be split by line.
- `Invoice.Total` must never be summed after a join to the lines: every invoice repeats once per line, and the sum fans out (P1: 20,848.62 instead of 2,328.60). Each fact carries the measure at its own grain, so no query needs that join.
- Consistency check between the facts: `SUM(fct_invoice.total_usd) = SUM(fct_invoice_line.amount_usd) = 2,328.60`, and per invoice the lines add up to the total.

Money is `DECIMAL`, not `DOUBLE` (P1 lesson: 37.620000000000005).
`fct_invoice_line` sums to `fct_invoice` in USD only; EUR lives only on `fct_invoice` (see Rounding).

## Dimensions

| Dimension | Grain (one row per ...) | Rows | Main attributes |
|---|---|---|---|
| `dim_customer` | one version of a customer (SCD type 2) | 59 after the first build, 61 after the simulated second load | `customer_key` (surrogate), `customer_id`, name, `city`, `country`, `valid_from`, `valid_to`, `is_current` |
| `dim_track` | one track | 3,503 | `track_id` (natural key, no history), track name, `album_title`, `artist_name`, `genre_name`, `media_type_name` |
| `dim_date` | one calendar day | 1,826 (2009-01-01 to 2013-12-31) | `date_key`, `date_day`, `year`, `quarter`, `month`, `month_start`, `day_of_week_iso`, `is_weekend` |

- Album, artist, genre and media type are flattened into `dim_track` (a star, not a snowflake). Every track has an album, genre and media type (checked: 0 NULLs), and artist comes through the album.
- `dim_date` has every calendar day, not only days with sales, so a month with no sales would still show up as 0.
- Employee (support rep) is not needed for the four questions, so it is left out for now.

## Exchange rate: where it lives and which rate counts

Rule: an invoice is converted with the last ECB rate published **on or before** the invoice date. The ECB publishes no rate on weekends and holidays, so the rate of the invoice date itself often does not exist.

| Invoice | Date | Day | ECB rate on that day? | Rate used | Total | In EUR |
|---|---|---|---|---|---|---|
| 1 | 2009-01-01 | Thursday, New Year | no | 1.3917 from 2008-12-31 | 1.98 USD | 1.98 / 1.3917 = 1.4227, rounded 1.42 EUR |
| 412 | 2013-12-22 | Sunday | no | 1.3655 from Friday 2013-12-20 | 1.99 USD | 1.99 / 1.3655 = 1.4573, rounded 1.46 EUR |

The rate is "USD per 1 EUR", so EUR = USD / rate. Invoice 1 is also the reason the rate ingest starts in December 2008.

Where it lives:
- `stg_rates`: one row per published date. It only removes the duplicate dates between monthly files (the one exception to "staging = the raw table, cleaned, no joins, no filters"). It does **not** filter on currency: a filter would hide a GBP row silently instead of reporting it. The currency rule is a test that fails instead: `accepted_values` on `quote` (`USD`) and `base` (`EUR`), placed on the **source** `raw.rates`, before the dedup. On `stg_rates` itself the test could pass by luck, if the dedup happened to keep only the USD row of each date. With `dbt build`, a failing source test stops the models downstream. Plus `unique` and `not_null` on `stg_rates.rate_date`.
- `int_rates_daily`: one row per calendar day, with the last rate on or before that day. The rule is implemented once, here. (The plan's target uses `int_invoice_rates`, one row per invoice; both are correct. The daily table can be reused for any table with dates.)

Trap in `int_rates_daily`: the calendar starts 2009-01-01, but the rate for that day is from 2008-12-31, a date that is not in the calendar. A "fill forward" over the calendar (left join the rates to the calendar, then `LAST_VALUE(rate IGNORE NULLS)` over the days) would never see 2008-12-31, and 1 January would get NULL. So the model must look up the rates themselves, not only the days in the calendar.

Decision: **standard SQL, candidates plus `ROW_NUMBER()`**, the same pattern as P1 question 12:

```sql
WITH candidates AS (
    SELECT
        c.date,
        r.rate_date,
        r.usd_per_eur,
        ROW_NUMBER() OVER (PARTITION BY c.date ORDER BY r.rate_date DESC) AS rn
    FROM calendar AS c
    JOIN stg_rates AS r
        ON r.rate_date <= c.date          -- every rate on or before the day
)
SELECT date, rate_date, usd_per_eur
FROM candidates
WHERE rn = 1                              -- the latest of them
```

Why not the alternatives:
- `ASOF JOIN ... ON c.date >= r.date` is DuckDB syntax. Snowflake has an as-of join too, but with a different syntax (`MATCH_CONDITION`), and the plan runs this project on Snowflake in week 3 (P4). The model would break there.
- A dbt macro that picks the syntax by `target.type` adds a second code path to maintain and test, for a model that standard SQL already handles. The plan suggests macros for P4, where the SQL really must differ.
- Plain `WHERE rn = 1` in a subquery instead of `QUALIFY`: `QUALIFY` works in DuckDB and Snowflake, but not in every warehouse; the subquery works everywhere.

Cost: the join makes every (day, earlier rate) pair, about 1,826 x 1,303 / 2, roughly 1.2 million rows. That is nothing for DuckDB or Snowflake. A lower bound such as "at most 7 days back" would make it smaller, but it would hide an assumption (a longer gap would silently drop the day), and date arithmetic is itself not portable. Not worth it at this size.

Ties: `stg_rates` has one row per `rate_date` (tested `unique`), so `ORDER BY r.rate_date DESC` has no ties and the result is deterministic.

Tests on `int_rates_daily`: `unique` and `not_null` on `date_day`; `usd_per_eur` and `rate_date` not NULL; `rate_date <= date_day`; `date_day - rate_date` between 0 and 4 days (the longest ECB gap is Easter, Thursday to Monday); row count equal to the calendar (1,826). The inner join drops a day that has no earlier rate at all, and the row count test catches that.
- `fct_invoice` stores `usd_per_eur`, `rate_date` and `total_eur` as columns, filled at build time from `int_rates_daily` on the invoice date.

Why a column in the fact and not a separate rate dimension: the rate is a fact about the sale (fixed at the moment of the sale, used together with the amount), not something we slice by. With the EUR amount in the fact, question 1 is a plain `SUM` with no extra join, and nobody can accidentally join on the wrong date or skip the as-of rule. A separate daily rate table still exists (`int_rates_daily`) for anyone who needs it.

Revenue per month in EUR is the sum of the invoices converted one by one, each at its own day's rate, not the monthly USD sum divided by an average rate.

### Rounding (decision)

Rule: **each invoice is converted and rounded to cents, then summed**: `total_eur = ROUND(total_usd / usd_per_eur, 2)`. Invoice 1 is 1.42 EUR, invoice 412 is 1.46 EUR, and the expected total is 1,733.53 EUR.

Why: an invoice is the unit in which money is stated. If the invoice had been issued in euros, it would have had an amount in cents, and that amount is what any report should add up. "Keep 6 decimals, round only for display" is also defensible (smaller total error), but then the monthly sum is not the sum of the invoice amounts anyone could see, and it can differ from the expected total by a few cents.

What this means for the lines: **`fct_invoice_line` has no EUR amount.** None of the four questions asks for revenue per genre or artist in euros, and converting each line and rounding it would not add up to the invoice: for example 14 lines of 0.99 USD at 1.39 are 14 x 0.71 = 9.94 EUR, while the invoice is 13.86 / 1.39 = 9.97 EUR. If EUR per genre is needed later, the invoice's EUR amount will be allocated to its lines (largest remainder, so the lines add up to the invoice exactly), not converted line by line. EUR exists in one place only: `fct_invoice.total_eur`.

## Question 4: "country at the time of sale"

A customer can move. "At the time of sale" means the country the customer had **on the invoice date**, not the country they have today.

- If `dim_customer` only kept the current row (SCD type 1), a move would rewrite history: all of the customer's old sales would jump to the new country.
- With SCD type 2 (part D), every change creates a new version with `valid_from` / `valid_to`, and the fact would point to the version that was valid on the invoice date. But SCD2 only knows history from the moment the snapshot starts (see the limitation below): for the invoices from 2009 to 2013 it knows nothing.
- **Decision: question 4 is answered with `fct_invoice.billing_country`.** `Invoice.BillingCountry` is written by the source system on the invoice at the moment of the sale and never changes afterwards. It is event-time data: it does not depend on when our pipeline started watching. In today's data it equals `Customer.Country` on all 412 invoices (checked: 0 differences).
- Caveat: a billing country is not always where the customer lives (someone can pay with an address abroad). For "country at the time of sale" it is still the best evidence the data has.
- `customer_key` (SCD2) is meant for customer attributes and for sales after the snapshot started; for those, `billing_country` and the SCD2 country can be compared as a data quality check. The facts do not carry it yet (see "Design vs implementation").

## What the model cannot answer

1. **Profit or margin.** Chinook has selling prices, but no cost price or royalties, so there is no cost to subtract.
2. **Anything within a day.** `InvoiceDate` has no time (every invoice is at 00:00:00), so sales per hour or the order of sales within a day are not possible.
3. **Customer country at the time of sale from customer history (SCD2), for 2009-2013.** The dbt snapshot runs for the first time in December 2026, so the first version of every customer gets `valid_from` = December 2026. All invoices are from 2009 to 2013, before any version existed: the as-of join finds no version that was valid then. Falling back to the first version would give the customer's country as of December 2026, which is exactly the "current country" that question 4 tries to avoid. SCD2 records history only from the moment it starts; it cannot rebuild the past. (Setting the first `valid_from` to 1900-01-01 would hide this, but it would claim, without evidence, that the customer always lived there.) This is why question 4 uses `billing_country`.
4. (bonus) **What customers actually paid in euros.** Every price is in USD. The EUR amounts are a conversion at the ECB reference rate, not the amount a European customer was charged.

## Design vs implementation (state at the P3 merge)

The first version of this design had the facts carry surrogate keys (`customer_key`, `date_key`). The code that was built carries natural keys instead. This is the actual state:

| Fact column | Designed | Built | Join |
|---|---|---|---|
| customer | `customer_key` (version valid on the invoice date) | `customer_id` | `dim_customer` on `customer_id` **and** `is_current` |
| date | `date_key` | `invoice_date` (DATE) | `dim_date` on `date_day` |

- **`customer_key` is not in the facts yet.** `dim_customer` is SCD2 and has `customer_key` (surrogate per version, from `customer_id` + `dbt_valid_from`). But its history starts in December 2026, so a point-in-time join (`valid_from <= invoice_date and invoice_date < valid_to`) finds no version for the 2009-2013 invoices (limitation 3 above, in "What the model cannot answer"). The interval is half-open, not `BETWEEN`: a closed version's `valid_to` equals the next version's `valid_from`, so `BETWEEN` would match both versions at that instant. `customer_key` comes with the stretch "point-in-time join", which has to decide what an invoice from before the first snapshot points to.
- **Until then, join on `customer_id` AND `is_current`.** On `customer_id` alone the join fans out, one row per version. After the simulated second load (two changed customers) that gives 426 rows and 2,405.84 USD instead of 412 and 2,328.60 (`scripts/check_second_load.sql`).
- **`date_key` stays in `dim_date` only.** The facts carry the date itself. A DATE is readable, typed and portable to Snowflake, and joining on it needs no conversion. `date_key` (yyyymmdd) is there for tools that expect an integer key.
- **Tests on the natural keys:** `not_null` and `relationships` from `customer_id` (both facts) to `dim_customer.customer_id`, and from `invoice_date` to `dim_date.date_day`; `not_null` on `billing_country`. `customer_id` repeats per version in `dim_customer`, which does not bother `relationships`: it only looks for child values with no match at all. It checks that the customer exists in some version, not that it is current.

## Diagram

```mermaid
erDiagram
    dim_date ||--o{ fct_invoice : "invoice_date = date_day"
    dim_customer ||--o{ fct_invoice : "customer_id (+ is_current)"
    dim_date ||--o{ fct_invoice_line : "invoice_date = date_day"
    dim_customer ||--o{ fct_invoice_line : "customer_id (+ is_current)"
    dim_track ||--o{ fct_invoice_line : "track_id"
    int_rates_daily ||..o{ fct_invoice : "rate on or before invoice date (build time)"

    fct_invoice {
        int invoice_id "grain: one invoice"
        int customer_id
        date invoice_date
        string billing_country
        decimal total_usd
        decimal usd_per_eur
        date rate_date
        decimal total_eur "rounded per invoice"
        int line_count
        int distinct_track_count
    }
    fct_invoice_line {
        int invoice_line_id "grain: one invoice line"
        int invoice_id
        int track_id
        int customer_id
        date invoice_date
        decimal unit_price_usd
        int quantity
        decimal amount_usd
    }
    dim_customer {
        string customer_key "one version of a customer (surrogate)"
        int customer_id
        string country
        timestamp valid_from
        timestamp valid_to
        bool is_current
    }
    dim_track {
        int track_id "one track, natural key"
        string album_title
        string artist_name
        string genre_name
    }
    dim_date {
        date date_day "one calendar day"
        int date_key
        int year
        int month
    }
    int_rates_daily {
        date date_day "one calendar day"
        decimal usd_per_eur
        date rate_date
    }
```
