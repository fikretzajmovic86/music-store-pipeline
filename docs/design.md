# Music store star schema: design

Written before any dbt code (P3 part A, step 1), and before looking at the target design in the plan. Updated at the P3 merge where the code differs (see "Design vs implementation"), and after the P3 stretch tasks: Spotify track matching, the point-in-time join, employee history, a unit test for the rates and an incremental line fact.

## Questions the model must answer

1. Revenue per month, in USD and in EUR.
2. Average invoice value per country.
3. Revenue per genre and per artist.
4. Revenue per customer country at the time of sale.

## Fact tables

Two facts, because the questions need two different grains.

| Fact | Grain (one row per ...) | Rows | Measures | Keys | Answers |
|---|---|---|---|---|---|
| `fct_invoice` | one invoice | 412 | `total_usd`, `total_eur`, `usd_per_eur`, `rate_date`, `line_count`, `distinct_track_count` | `invoice_id` (degenerate), `customer_key` (version at the sale), `customer_id`, `sales_rep_employee_key`, `sales_rep_employee_id`, `invoice_date`, `billing_country` (degenerate) | 1, 2, 4 |
| `fct_invoice_line` | one invoice line (one track on one invoice), incremental | 2,240 | `unit_price_usd`, `quantity`, `amount_usd` | `invoice_line_id`, `invoice_id` (degenerate), `track_id`, `customer_id`, `invoice_date` | 3 |

Extra columns on `fct_invoice`:
- `rate_date`: the date of the rate that was actually used. It makes the as-of rule visible and testable: the plan expects 122 invoices where `rate_date <> invoice_date` (checked against the calendar: 122 invoices fall on a weekend or an ECB/TARGET holiday).
- `line_count` and `distinct_track_count`: number of lines and of different tracks on the invoice. Today they are equal on all 412 invoices (no track twice on one invoice); invoices have 1, 2, 4, 6, 9 or 14 lines.
- `billing_country`: the country written on the invoice (see question 4).
- `customer_key`: the customer version valid on the invoice date (see "Point-in-time join").
- `sales_rep_employee_key` and `sales_rep_employee_id`: the support rep as at the sale (see "Sales rep with history").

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
| `dim_customer` | one version of a customer (SCD type 2) | 59 after the first build, 61 after the simulated second load | `customer_key` (surrogate), `customer_id`, name, `city`, `country`, `support_rep_id`, `valid_from`, `valid_to`, `is_current`, `version_number`, `is_valid_from_assumed`, `snapshot_valid_from` |
| `dim_employee` | one version of an employee (SCD type 2) | 8 | `employee_key` (surrogate), `employee_id`, `full_name`, `title`, `reports_to`, `valid_from`, `valid_to`, `is_current`, `is_valid_from_assumed`, `snapshot_valid_from` |
| `dim_track` | one track | 3,503 | `track_id` (natural key, no history), track name, `album_title`, `artist_name`, `genre_name`, `media_type_name` |
| `dim_date` | one calendar day | 1,826 (2009-01-01 to 2013-12-31) | `date_key`, `date_day`, `year`, `quarter`, `month`, `month_start`, `day_of_week_iso`, `is_weekend` |
| `dim_track_spotify` | one track (the grain of `dim_track`) | 3,503 | `track_id`, `is_matched`, `match_method`, `rejected_reason`, `spotify_track_id`, `popularity`, audio features (see "Track matching") |

- Album, artist, genre and media type are flattened into `dim_track` (a star, not a snowflake). Every track has an album, genre and media type (checked: 0 NULLs), and artist comes through the album.
- `dim_date` has every calendar day, not only days with sales, so a month with no sales would still show up as 0.
- Employee (support rep) is not needed for the four questions. It was added later as `dim_employee`, with history (see "Sales rep with history").
- `dim_track_spotify` is a separate table with the grain of `dim_track`, not new columns on it: its attributes come from another source with another lifecycle (a one-off public snapshot), and most tracks have none.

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

**Unit test** (`models/intermediate/_unit_tests.yml`). The plan names `int_invoice_rates` (one row per invoice). Here the as-of rule lives in `int_rates_daily` (one row per day), so the test feeds fixed rows of `dim_date` and `stg_rates` into the model and compares the output with expected rows:

| Day | Kind | Expected rate_date |
|---|---|---|
| 2010-03-03 | working day (Wednesday) | 2010-03-03, its own rate |
| 2010-03-06 | Saturday | 2010-03-05, Friday |
| 2010-04-05 | holiday (Easter Monday; Good Friday 04-02 has no rate either) | 2010-04-01, Thursday |

The input has two traps: a rate on the day before the working day (2010-03-02) and a rate after the Saturday (2010-03-08). The data tests check the real data (`rate_date <= date_day`, at most 4 days old, control values). The unit test checks the logic on days chosen on purpose, independent of what the warehouse holds.

Proof: with `<=` changed to `<` in the join, the test fails. The working day gets 2010-03-02 / 1.3640 instead of its own rate 2010-03-03 / 1.3600. Saturday and the holiday stay correct, which shows why the working day must be in the test: only the "on the day itself" case tells `<=` and `<` apart.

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
- `customer_key` (SCD2) is meant for customer attributes and for sales after the snapshot started; for those, `billing_country` and the SCD2 country can be compared as a data quality check. Since the point-in-time stretch `fct_invoice` carries it, but for 2009-2013 it rests on the 1900-01-01 assumption (see "Point-in-time join"), so question 4 stays on `billing_country`.

## What the model cannot answer

1. **Profit or margin.** Chinook has selling prices, but no cost price or royalties, so there is no cost to subtract.
2. **Anything within a day.** `InvoiceDate` has no time (every invoice is at 00:00:00), so sales per hour or the order of sales within a day are not possible.
3. **Customer country at the time of sale from customer history (SCD2), for 2009-2013.** The dbt snapshot runs for the first time in December 2026, so the first version of every customer gets `valid_from` = December 2026. All invoices are from 2009 to 2013, before any version existed: the as-of join finds no version that was valid then. Falling back to the first version would give the customer's country as of December 2026, which is exactly the "current country" that question 4 tries to avoid. SCD2 records history only from the moment it starts; it cannot rebuild the past. (Setting the first `valid_from` to 1900-01-01 would hide this, but it would claim, without evidence, that the customer always lived there.) The point-in-time stretch does exactly that, on purpose and marked as an assumption (`is_valid_from_assumed`), so that every invoice has a `customer_key`. It does not rebuild the past either. This is why question 4 uses `billing_country`.
4. (bonus) **What customers actually paid in euros.** Every price is in USD. The EUR amounts are a conversion at the ECB reference rate, not the amount a European customer was charged.

## Design vs implementation (updated after the P3 stretch)

The first version of this design had the facts carry surrogate keys (`customer_key`, `date_key`). The code built at the merge carried natural keys instead; `customer_key` came later with the point-in-time stretch. This is the actual state:

| Fact column | Designed | Built | Join |
|---|---|---|---|
| customer | `customer_key` (version valid on the invoice date) | `fct_invoice`: `customer_key` and `customer_id` (point-in-time join, see below); `fct_invoice_line`: `customer_id` | `dim_customer` on `customer_key` (as at the sale), or on `customer_id` **and** `is_current` (today) |
| date | `date_key` | `invoice_date` (DATE) | `dim_date` on `date_day` |

- **`customer_key` is in `fct_invoice` since the point-in-time join stretch.** The join is half-open, not `BETWEEN`: a closed version's `valid_to` equals the next version's `valid_from`, so `BETWEEN` would match both versions at that instant. It finds a version for the 2009-2013 invoices only because of the 1900-01-01 assumption (see "Point-in-time join"). `fct_invoice_line` still carries `customer_id` only.
- **For today's attributes, join on `customer_id` AND `is_current`.** On `customer_id` alone the join fans out, one row per version. After the simulated second load (two changed customers) that gives 426 rows and 2,405.84 USD instead of 412 and 2,328.60 (`scripts/check_second_load.sql`).
- **`date_key` stays in `dim_date` only.** The facts carry the date itself. A DATE is readable, typed and portable to Snowflake, and joining on it needs no conversion. `date_key` (yyyymmdd) is there for tools that expect an integer key.
- **Tests on the natural keys:** `not_null` and `relationships` from `customer_id` (both facts) to `dim_customer.customer_id`, and from `invoice_date` to `dim_date.date_day`; `not_null` on `billing_country`. Since the stretch also `not_null` and `relationships` on `customer_key` and `sales_rep_employee_key`, plus singular tests for the point-in-time path. `customer_id` repeats per version in `dim_customer`, which does not bother `relationships`: it only looks for child values with no match at all. It checks that the customer exists in some version, not that it is current.

## Point-in-time join (P3 stretch)

`fct_invoice` now carries `customer_key`: the version of the customer that was valid on the invoice date.

```sql
left join dim_customer as c
    on  c.customer_id = i.customer_id
    and c.valid_from <= cast(i.invoice_date as timestamp)
    and cast(i.invoice_date as timestamp) < c.valid_to
```

- **The problem.** The snapshot first ran in December 2026, so every first version started then. All 412 invoices are from 2009 to 2013, before any version existed, and the join found nothing (limitation 3 in "What the model cannot answer").
- **The rule.** The first version of every customer is valid from **1900-01-01**. Later versions keep the snapshot's `dbt_valid_from`. `is_valid_from_assumed` marks the rows where the rule is used, and `snapshot_valid_from` keeps the original date.
- **Why 1900-01-01 is an assumption, not a fact.** We know what a customer looked like from the first snapshot on. Before that we know nothing: the customer may have lived somewhere else in 2009. Moving the start to 1900 claims, without evidence, that the oldest version we have was also true for the whole time before it. The date itself means nothing either. It is only "earlier than any invoice". A change we saw happen (customer 1 moving to Porto in the second load) is a fact, so later versions keep their real start. This is why `billing_country` stays the evidence for question 4: it was written on the invoice at the time of sale, and it does not depend on this assumption. Today both give the same countries, because no customer changed between 2009 and the first snapshot that we know of.
- **customer_key is still computed from `dbt_valid_from`, not from the changed `valid_from`.** A key built from the changed date would still be unique today, but it would depend on the rule. If the rule moved (to 2000-01-01, or to a real start date from a CRM), every first-version key would get a new hash, and every fact row that stored the old key would point to nothing. `dbt_valid_from` never changes once the snapshot wrote it, so the key stays stable and can always be traced back to its snapshot row.
- **Result** (after the simulated second load, where customer 1 moved from Brazil to Portugal): 412 invoices, 2,328.60 USD, every invoice has a `customer_key`.

| Country | By the version valid at the sale | By the current version (`is_current`) |
|---|---|---|
| Brazil | 35 invoices, 190.10 | 28 invoices, 150.48 |
| Portugal | 14 invoices, 77.24 | 21 invoices, 116.86 |

  Customer 1's 7 invoices (39.62 USD) are from 2009 to 2013, when the version said Brazil. The current version moves them to Portugal, which is exactly what question 4 must avoid.
- **Tests:** `customer_key` is `not_null` and has a `relationships` test to `dim_customer`. A singular test (`assert_fct_invoice_customer_version_valid`) checks that the version belongs to the invoice's own customer and that the invoice date falls inside its interval. `relationships` alone only checks that the key exists somewhere. Two `expression_is_true` on `dim_customer` check that the 1900 date is on the first version and only there. The existing test checks no gaps, no overlaps and one current version per customer.

## Sales rep with history (P3 stretch)

- **`dim_employee`**: SCD type 2 on the snapshot `snap_employees` (check strategy, explicit `check_cols`, `hard_deletes: invalidate`), built the same way as `dim_customer`. First version valid from 1900-01-01 (the same assumption, `is_valid_from_assumed`). `employee_key` comes from `employee_id` + `snapshot_valid_from`, the current version has `valid_to` = 9999-12-31, and a test checks one current version per employee with no gaps or overlaps.
- **The path to the sales rep.** Chinook has no rep on the invoice. The rep belongs to the customer (`Customer.SupportRepId`). So `fct_invoice` gets the rep in two point-in-time steps, both on the invoice date:

  invoice → customer version valid on the invoice date → its `support_rep_id` → employee version valid on the invoice date

  - `support_rep_id` from the **current** customer would move a customer's old sales to their new rep, if the rep changed.
  - The **current** employee would show today's title or manager on a sale from 2010.
- **Columns on `fct_invoice`:** `sales_rep_employee_key` (`not_null`, `relationships` to `dim_employee`) and `sales_rep_employee_id`. A singular test (`assert_fct_invoice_sales_rep_valid`) checks the whole path: the employee is the rep of the customer version, and the employee version is valid on the invoice date.
- **Result** (`analyses/revenue_per_sales_rep.sql`):

| Sales rep | Invoices | USD |
|---|---|---|
| Jane Peacock | 146 | 833.04 |
| Margaret Park | 140 | 775.40 |
| Steve Johnson | 126 | 720.16 |

  Together 412 invoices and 2,328.60. Every invoice has a rep.
- **Same limitation as for customers.** The employee history starts with the first snapshot, so for 2009 to 2013 every employee is their first version (assumed). If a rep was promoted in 2011, this model cannot know.

## Incremental fct_invoice_line (P3 stretch)

- **Config:** `materialized = 'incremental'`, `unique_key = 'invoice_line_id'`, `incremental_strategy = 'delete+insert'`, `on_schema_change = 'fail'`.
- **Filter on later runs:** `where invoice_date >= (select max(invoice_date) from {{ this }})`. `>=` and not `>`: lines that arrive later for the newest day already in the table are still taken. Those lines are processed again on every run, and `delete+insert` on `invoice_line_id` first deletes the rows with the same key, so a line is never duplicated.
- **`delete+insert`, not `merge`:** the same behaviour on DuckDB and on Snowflake (P4).
- **Result:** `--full-refresh` followed by two normal runs. All three times 2,240 rows, 2,240 distinct `invoice_line_id` and 2,328.60. A normal run processes 1 line (the only line on 2013-12-22). The existing tests (`unique` on `invoice_line_id`, `equal_rowcount` with `stg_invoice_lines`, the reconciliation with raw) prove that no line was lost or doubled.

**What the filter misses when an old line is corrected in the source.**
- The filter only looks at the newest invoice date. A correction of an **older** line (a new price, quantity or track on an invoice from 2009) is never selected again, so the table keeps the old value. A **deleted** line is never removed either, because `delete+insert` only deletes keys that are in the new batch.
- Checked: setting line 1 (invoice 1, 2009-01-01) to 9.99 in `raw.InvoiceLine` and running the model normally left the fact at 0.99, while `stg_invoice_lines` showed 9.99. Only `--full-refresh` brought the 9.99 in. Which test notices depends on the correction (each case run on a copy with everything downstream of the invoices and lines): price on the line only fails `assert_fct_invoice_lines_add_up`, because staging no longer adds up to the invoice total; price on the line and on the invoice total fails `assert_facts_reconcile`; a corrected `TrackId` fails **nothing**, because no count and no sum changes. With `dbt build --select fct_invoice_line` alone, the price on the line fails nothing either: the test that sees it hangs on `fct_invoice`.
- The real cause: Chinook has no "last modified" column. A filter on the business date (`invoice_date`) can only find new invoices, not changed ones.
- Options:
  1. `dbt build --full-refresh` on a schedule. Cheap here: 2,240 rows.
  2. A lookback window (`invoice_date >= max - N days`). It catches corrections within N days, and nothing older.
  3. An `updated_at` column in the source, filtered on instead of `invoice_date`. This is the proper fix, but the source has to provide it.
  4. A test that compares the fact with staging line by line. It catches the drift, but it reads the whole table on every run, which costs what incremental was meant to save.
- At this size, incremental saves nothing. It is here to learn the pattern and its limits.

## Diagram

```mermaid
erDiagram
    dim_date ||--o{ fct_invoice : "invoice_date = date_day"
    dim_customer ||--o{ fct_invoice : "customer_key (version at sale)"
    dim_employee ||--o{ fct_invoice : "sales_rep_employee_key (version at sale)"
    dim_date ||--o{ fct_invoice_line : "invoice_date = date_day"
    dim_customer ||--o{ fct_invoice_line : "customer_id (+ is_current)"
    dim_track ||--o{ fct_invoice_line : "track_id"
    dim_track ||--|| dim_track_spotify : "track_id (same grain)"
    int_rates_daily ||..o{ fct_invoice : "rate on or before invoice date (build time)"

    fct_invoice {
        int invoice_id "grain: one invoice"
        string customer_key "version valid at sale"
        int customer_id
        string sales_rep_employee_key "version valid at sale"
        int sales_rep_employee_id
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
        int invoice_line_id "grain: one invoice line (incremental)"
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
        int support_rep_id
        timestamp valid_from "1900-01-01 for first version (assumed)"
        bool is_valid_from_assumed
        timestamp valid_to
        bool is_current
    }
    dim_track {
        int track_id "one track, natural key"
        string album_title
        string artist_name
        string genre_name
    }
    dim_employee {
        string employee_key "one version of an employee (surrogate)"
        int employee_id
        string full_name
        string title
        timestamp valid_from
        timestamp valid_to
        bool is_current
    }
    dim_track_spotify {
        int track_id "one Chinook track"
        bool is_matched
        string match_method
        string spotify_track_id "only when matched"
        int popularity "at dataset export time"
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

## Track matching (P3 stretch: Spotify, draft before code)

**Goal: give each Chinook track the Spotify attributes of the same recording**, where one exists. The attributes are popularity and the audio features (tempo, energy, liveness, ...). The grain of `dim_track` (one row per Chinook track) does not change.

Why "same recording" and not "same song": the attributes describe a recording. A 26-minute live "Dazed And Confused" does not have the tempo, liveness or popularity of the 6-minute studio remaster. A match to another recording of the song would put wrong numbers on the track. The plan prefers a smaller correct number to a larger wrong one, so a name match is **not** a match when the duration does not fit, or when only one side comes from a live release (point 5). All numbers below were checked on the data.

### 1. Normalization

Names side by side, for artists that are in both sources:

| Artist | Chinook | Spotify | Difference |
|---|---|---|---|
| Pink Floyd | Us And Them | Us and Them | case |
| Led Zeppelin | Stairway To Heaven | Stairway to Heaven - Remaster | case, remaster suffix |
| Led Zeppelin | Dazed And Confused | Dazed and Confused - 1990 Remaster | case, suffix with year |
| Led Zeppelin | Rock & Roll | Rock and Roll - Remaster | `&` vs `and`, suffix |
| Led Zeppelin | Communication Breakdown(2), Communication Breakdown(3) | (not in Spotify) | Chinook numbers repeated titles |
| Nirvana | Smells Like Teen Spirit | Smells Like Teen Spirit / Smells Like Teen Spirit - Remastered 2021 | two Spotify releases |
| Nirvana | Been A Son | Been A Son - BBC Mark Goodier Session | a session: another recording |
| Legião Urbana | 1º De Julho | 1° De Julho | ordinal sign vs degree sign |
| Legião Urbana | Pais E Filhos | Pais e Filhos - Ao Vivo | case, live marker: goes into the live flag, not the key (point 5) |
| Iron Maiden | 01 - Prowler | (not in Spotify) | Chinook has track numbers in the name |
| Santana | Smooth | Smooth (feat. Rob Thomas) | featured artist in the title |

**Which suffixes are removed.** The suffix is either the last group in brackets at the end of the name ("Big City Nights (2015 - Remaster)") or the text after the **last** " - " that has no brackets in it, so "Song - Part 2 - Remastered" keeps "song - part 2". Brackets are checked first: the " - " inside "(2015 - Remaster)" is not a suffix separator (see "Review of unmatched pairs"). It is removed only when both hold:
- it contains a word that names the same recording: `remaster`, `remastered`, `mono`, `stereo`;
- it contains **no** word that names another recording: the live words of `macros/live_words.sql` (`live`, `ao vivo`, `en vivo`, `acustico`, `unplugged`, `mtv`, see point 5), `session(s)`, `edit`, `version`, `mix`, `remix`, `outtake`, `b-side`, `demo`, `acoustic`, `instrumental`.

The second condition matters because one suffix can name both. "Ruby Tuesday - Live / Remastered 2009" is a remastered **live** recording, and "Nightwish - Demo, Remastered" is a remastered demo. An earlier version of the macro removed everything after " - " as soon as "remaster" appeared anywhere. That turned these names into "ruby tuesday" and "nightwish", the keys of the studio recordings. 63 Spotify names were affected, 25 of them live; none of the 434 name matches changed. Both names are now cases in `check_name_keys`. RE2, DuckDB's regex engine, has no lookahead, so "remove unless it contains" is a `CASE WHEN` with `regexp_matches`, not a single `regexp_replace`.

**Precedence for "Mono Version" and "Stereo Mix".** `version` and `mix` are on the keep list, but these two suffixes name the same recording. The phrases `mono|stereo|remaster|remastered` + `version|mix` count as one same-recording phrase and are taken out of the suffix **before** the keep-word check:
- removed: "Mono Version", "Stereo Mix", "2009 Remastered Version";
- kept: "Single Version; 2019 Remaster", "Stereo Remix" (`remix` is not part of the phrase), "Alternate Mix; 2006 Remaster".

Apart from remaster, only 7 pairs depended on these words:

| Pair | Duration difference | Decision |
|---|---|---|
| Rolling Stones and The Who, "Mono Version" / "Stereo Version" (4 pairs) | about 1 s | **removed**: the same recording in another mix |
| Nirvana, "Been A Son - BBC ... Session" | 12 s | kept: a radio session is another recording |
| The Who, "The Seeker - Edit" | 14 s | kept: an edit is a shortened recording |
| Antônio Carlos Jobim, "Corcovado (Quiet Nights Of Quiet Stars)", Single Version | 66 s | kept: another recording |

That is 3 matches fewer than with the long list (138 to 135 normalized), all three different recordings.

Rules, in the order they run, each with a case it fixes and a case where it goes wrong:

| Rule | Fixes | Goes wrong |
|---|---|---|
| `lower` + `trim` (the "exact" method) | "Us And Them" = "Us and Them" | nothing found; it only removes differences that carry no meaning |
| `º` and `°` to `o` (`translate`) | "1º De Julho" = "1° De Julho" | nothing found; neither sign is punctuation, so the punctuation rule does not catch them |
| Remove accents (`strip_accents`) | "O Amor Nao Sabe Esperar" (Chinook) = "O Amor Não Sabe Esperar" (Spotify) | an accent can be the only difference between two words, e.g. Portuguese "é" (is) and "e" (and). Not seen within one artist here. It also removes Japanese voicing marks: "ながれ星" becomes "なかれ星". Gain: 5 tracks |
| Remove `(feat. ...)` and ` - feat. ...` (before the suffix rule, so "Song - Remastered (feat. X)" ends in its suffix again) | "Smooth" = "Smooth (feat. Rob Thomas)" | a "feat." version can be another recording: "Boulevard of Broken Dreams (feat. ... The American Idiot Broadway Company)" is the Broadway cast. Here Green Day's studio track also exists and wins the dedup (point 2), but for a song with only a cast version the match would be wrong. Point 5 is the safety net |
| Remove the last bracket group or ` - ...` suffix when it contains `remaster(ed)`, `mono` or `stereo` and no keep word | "Black Dog - Remaster" = "Black Dog" | same name, different recording: "Stairway To Heaven" from the live album *The Song Remains The Same* (657,293 ms) matches the studio remaster (482,830 ms). Point 5 rejects it. Removing everything after " - " would be much worse: "Olodum - Alegria Geral" would become "olodum", the artist's name |
| Remove a bare live marker at the end: ` - Ao Vivo`, ` - Live`, `(Live)`, `(Ao Vivo)`, `(Acústico)`, `en vivo`; it can repeat ("(Ao Vivo) (Live)") | "Sem Essa de Malandro Agulha" (Chinook *Ao Vivo*) = "Sem Essa De Malandro Agulha - Ao Vivo" | allowed ONLY because the marker is not lost: `track_name_is_live` keeps it as a flag on both sides, and gate 2 (point 5) rejects live against studio. "Pais E Filhos" (studio) now has a name match with "Pais e Filhos - Ao Vivo", rejected by duration (27 s). Only a bare marker: "(Ao Vivo II)" and "- Live in Wacken 2017" stay in the key. Only the end of the name, so "Show Me How to Live" is safe |
| Keep every other suffix (session, edit, demo, ...) | "The Seeker" does not match "The Seeker - Edit" | Chinook live albums name their tracks without a suffix, so a Chinook live track still matches the studio version by name. Point 5 catches that |
| Remove a single digit in parentheses glued to the end, `\(\d\)$` | "Communication Breakdown(2)" = "Communication Breakdown" | a wider rule `\(\d+\)` would cut a year: "Mensagen De Amor (2000)" |
| Remove a leading track number `^\d{1,2} - ` | "01 - Prowler" = "Prowler" | a title that really starts with a number and a dash. Not seen, but possible |
| `&` to `and` | "Rock & Roll" = "Rock and Roll" | `&` inside a word: "R&B" becomes "randb" (harmless if both sides do it) |
| Delete apostrophes, turn every other punctuation sign (`[[:punct:]]`) into a space, collapse spaces | "Can't" = "Cant", "Trac-Trac" = "Trac Trac", "Pavuna/Luz" = "Pavuna / Luz" | deleting the other signs too glued words together: "Trac-Trac" became "tractrac" (see "Review of unmatched pairs"). Removing everything except `[a-z0-9 ]` instead would delete all non-Latin titles: 4,045 Spotify track-artist rows (Japanese, Korean, ...) would become empty (point 4) |

Artists are compared with `lower` + `trim` only, after splitting Spotify's `artists` on `;`.

**One macro, both sides.** The rules live in two macros, `track_name_key(column)` and `artist_key(column)`. Spotify and Chinook call the same macros, so the two sides cannot drift apart.
- The plan calls them from both staging models. This design calls them one step later, in `int_spotify_track_artists` and `int_track_matched`.
- Reason: the artist key only exists after Spotify's `artists` is split on `;`, and the split changes the number of rows, which staging must not do. Computing the name key in staging and the artist key in intermediate would split one match key over two layers.
- Keeping both keys in the model where the match key is complete means one place to read and test per side. Staging stays rename and cast only.

Portability: `strip_accents` and the regex flags are DuckDB functions. Snowflake has no `strip_accents`, so in P4 the macro needs a Snowflake version with `TRANSLATE` and an explicit accent map. A macro is exactly where such a difference belongs.

### 2. Where the deduplication happens

Staging does not change the number of rows. `stg_spotify_tracks` keeps all 114,000 rows: it renames, casts and drops `column00`, nothing else. The reduction happens in the intermediate layer:

1. **`int_spotify_tracks`**: one row per `track_id` (89,741). The descriptive columns are identical within a `track_id` (checked; a singular test keeps it true). `popularity` = max over the track's rows, because it differs for 720 tracks.
2. **`int_spotify_track_artists`**: one row per (`track_id`, artist), from `artists` split on `;` (123,424 rows). The keys are computed here with the macros.
3. **`int_spotify_lookup`**: one row per (method, name key, artist key, `is_live`), 222,139 rows (111,389 exact + 110,750 normalized), chosen with `ROW_NUMBER()` in this order:
   1. without a removed suffix (remaster, mono, stereo) before with one, so the original title wins;
   2. higher `popularity` first;
   3. smaller `track_id` first.

Why `popularity` alone is not enough:
- **Ties.** Of 7,163 normalized keys with more than one release, 1,417 have two or more releases with the same top popularity. Without the last rule the pick would be random, and could differ between two runs.
- **It is not a stable value.** It differs within one `track_id` (720 tracks), and a new export of the file will move it. A choice that depends only on popularity can change with every refresh.
- **It measures a release, not a recording.** "Eddie" by Red Hot Chili Peppers has 71 as a single, 66 on the album and 0 on a compilation.

**Why `is_live` is part of the grain.** The normalized key no longer contains a bare live marker, so "Daughter - Remastered" (*Vs.*) and "Daughter - Live" share the key "daughter". With one row per key, the more popular live release won, and the studio track on *Vs.* lost its accepted match. With `is_live` in the partition, the lookup keeps one live and one studio candidate, and `int_track_matched` prefers the one whose live flag equals the Chinook track's. 19 Chinook tracks have both candidates. This also fixed "On A Plain" (point 5), whose studio release had lost the tie-break to *MTV Unplugged*.

Because the original title comes first, the exact and the normalized lookup pick the same Spotify track for all 299 tracks that match both ways, per live flag (checked: 0 differences).

Duration is not used to choose between releases. It is used only afterwards, to accept or reject the chosen one (point 5).

### 3. `match_method` and `int_track_matched`

**`int_track_matched`**: one row per Chinook track (3,503), the step before `dim_track_spotify`. Its columns:
- `track_id` (Chinook) and `spotify_track_id`;
- `is_matched`;
- `match_method`;
- `duration_diff_ms`;
- `rejected_reason`;
- `chinook_is_live` and `spotify_is_live` (gate 2: macro `is_live_text` on the album title or `track_name_is_live` on the end of the track name, the same rule on both sides);
- `name_key_normalized` (the Chinook key, tested to never be `''`).

| `match_method` | Meaning | Tracks |
|---|---|---|
| `exact` | name and artist equal after `lower` + `trim`, and both gates of point 5 passed | 243 |
| `normalized` | equal only after the rules of point 1, and both gates passed | 120 |
| `NULL` | no match (`is_matched = false`) | 3,140 |

The 3,140 unmatched tracks are of three kinds:
- 3,020 have no name match at all (`rejected_reason` NULL);
- 93 have a name match rejected by duration (`rejected_reason = 'duration'`);
- 27 have a name match rejected because only one side is live (`rejected_reason = 'live_mismatch'`).

If both gates fail, the first one (duration) is recorded. `spotify_track_id` and `duration_diff_ms` are kept for rejected rows, so every rejection stays visible.

A track that matches by both rules gets `exact`, because the strictest rule that matches wins. The two lookups are combined with a `method_rank` (1 exact, 2 normalized), and `ROW_NUMBER() OVER (PARTITION BY track_id ORDER BY <same live flag first>, method_rank)` keeps one row. The live flag comes first: a Chinook live track with an exact studio candidate and a normalized live candidate gets the live one, because the goal is the same recording.

**299 vs 297.** By name, 299 tracks match exactly. The plan's 297 matches only on the first artist of Spotify's `artists` list, while this design matches on any artist in the list (checked: 297 with the first artist only).

### 4. Empty names

- In SQL `NULL = NULL` is not true, but `'' = ''` is. If normalization reduced a name to an empty string on both sides, all such names of one artist would match each other.
- With the naive `[^a-z0-9 ]` rule, 4,045 Spotify rows become empty, and the dedup would also collapse all of an artist's non-Latin songs into one "song".
- Even with `[[:punct:]]`, three Spotify rows ("+", "???%") and one Chinook track ("\"?\"" by Lost) become empty.
- Rule: the macro ends in `NULLIF(..., '')`, so an empty key is NULL and never joins. The Spotify row without name and artist (index 65900) is NULL from the start and drops out the same way.
- Test: no key is an empty string, in either source.

### 5. Proof that a match is right: two gates

**Gate 1, duration.** Both sources have the track's duration: Chinook `Milliseconds` and Spotify `duration_ms`.
- **Rule:** a name match counts only if `duration_diff_ms = abs(chinook_ms - spotify_ms) <= 10,000`.
- **By name:** 483 tracks match (293 exact, 190 normalized; 299 match exactly, but 6 of them take a normalized live candidate).
- **Within 10 s:** 390 (255 exact, 135 normalized).
- **More than 30 s off (42):** almost all are Chinook live albums matched to a studio track by name:
  - "Dazed And Confused" from *The Song Remains The Same*: 1,612,329 ms vs 386,373 ms;
  - Deep Purple "Space Truckin'" from *The Final Concerts*: 1,196,094 ms vs 272,996 ms;
  - two of the three Chinook "Stairway To Heaven" (live): only the studio one on *IV* is within 10 s.
- **10 to 30 s off (51):** mixed. Some are live versions that happen to be close, for example Ozzy Osbourne "Crazy Train" from the live album *Tribute* (29 s). One threshold rejects them all.
- **The cost of dedup before the join, which the plan requires.** The lookup picks one Spotify release per name and artist before it sees the Chinook duration. So a track is rejected even when another release would fit:
  - Rolling Stones "Paint It Black" (Chinook 226 s): a 224 s release exists, but the more popular *Aftermath* release (202 s) was picked.
  - This loses 1 track. It is accepted as the price of a simple, deterministic dedup.
  - Nirvana "On A Plain" was the second case: the *MTV Unplugged* release (225 s) won a popularity tie against *Nevermind* (194 s). Since `is_live` is part of the lookup grain (point 2), the studio release is its own candidate, and the track is accepted.

**Gate 2, live on one side only.** Duration alone lets in wrong pairs, because a live version can last almost as long as the studio version:

| Chinook album | Track | Spotify release | Duration difference |
|---|---|---|---|
| *Live After Death* (Iron Maiden) | Flight Of Icarus | Piece of Mind (2015 Remaster) | 0.8 s |
| *Live On Two Legs* (Pearl Jam) | Nothingman | Vitalogy | 4.2 s |
| *Unplugged* (Eric Clapton) | Tears In Heaven | Rush (soundtrack) | 3.0 s |

- **Rule:** `is_live` is computed on both sides from the words `live`, `ao vivo`, `en vivo`, `acustico`/`acústico`, `unplugged`, `mtv` as whole words, in the album title OR at the end of the track name (the text after the last " - ", or the last group in brackets: macro `track_name_is_live`). The same rule on both sides. Only the end of the name, so "Live And Let Die" by Guns N' Roses is not live. A pair is rejected when `is_live` differs.
- **One word list.** The words are in `macros/live_words.sql`: `live_marker_words()` (removed from the key and live) and `live_album_words()` (`unplugged`, `mtv`: live, never removed). `track_name_key`, `is_live_text` and the keep list of the suffix rule read the same macros. Found in review: `en vivo` was removed from the key but missing from `is_live_text`, so "Tren al Sur (En Vivo)" (435 s) counted as studio and pushed out "Tren Al Sur" (337 s). No Chinook match changed, but it broke the condition of point 6: a marker may leave the key only if it stays in `is_live`. Case 44 in `check_name_keys` keeps it fixed.
- The track name part became necessary with the live marker rule of point 1: the key no longer says "(Live)", so the flag is the only place where it still counts. Example: Judas Priest "Breaking The Law (Live)" on the compilation *Living After Midnight* is 9.6 s from the studio track, inside the duration gate. Only the name says it is live.
- **Result:** 27 of the 390 duration-checked pairs are rejected:
  - 22 Chinook live tracks matched to a studio release (Iron Maiden, Nirvana *From The Muddy Banks Of The Wishkah*, Pearl Jam, Titãs *Acústico*, Eric Clapton *Unplugged*, Judas Priest "Breaking The Law (Live)", ...);
  - 5 the other way round, a Chinook studio or compilation track matched to a Spotify live one: Os Paralamas "Saber Amar" (*Arquivo II*), Cidade Negra "Onde Você Mora?" and "Pensamento" (*Cidade Negra - Hits*, Spotify "(Acústico)"), Marisa Monte "A Menina Dança" (*Barulhinho Bom*), Caetano Veloso "A Luz De Tieta" (*Prenda Minha*). Some of these may be the same recording on a compilation, but nothing in the Chinook data says so: a smaller correct number.
- **Live on both sides stays matched:** Djavan "Acelerou" from *Djavan Ao Vivo* (Vol. 1 and Vol. 02) matches Spotify *Djavan "Ao Vivo"*. These two pairs are correct.
- **Limitation, with the known count:** a live album whose title has none of these words is not detected. Known cases, both live albums by Iron Maiden, with at least 4 accepted pairs: *A Real Dead One* has 1 ("The Number Of The Beast") and *Rock In Rio* has 3 ("The Wicker Man", "Blood Brothers", "The Number Of The Beast"). *The Song Remains The Same* has the same problem, but its tracks are already rejected by duration. Other undetected live albums may exist. The words list can be extended, but a title alone cannot prove a recording is live.
- **Accepted after both gates: 363 of 3,503 (10.4%)**, 243 exact and 120 normalized.

Album title is not used as a general second signal (only 83 of the 354 duration-checked pairs before the unmatched-pairs review have the same album name), because Spotify album titles carry "(Remastered)", "(Deluxe)" and compilations. It is used only for the live words.

### 6. Review of unmatched pairs

`analyses/unmatched_pairs.sql` takes every Chinook track without a name match whose artist is on Spotify (2,199 before this review, 2,150 after) and shows the one most similar Spotify name of the same artist: `jaro_winkler_similarity` on the normalized keys, ties broken by the smaller duration difference, then `spotify_track_id`. 20 of the first 60, with the rules as they were before the review:

| # | Chinook | Spotify | Artist | Chinook album | Similarity | Δ duration | Group | What it shows |
|---|---|---|---|---|---|---|---|---|
| 1 | Sem Essa de Malandro Agulha | Sem Essa De Malandro Agulha - Ao Vivo | Zeca Pagodinho | Ao Vivo [IMPORT] | 0.954 | 0.1 s | same recording, rule misses it | live marker (pattern A) |
| 2 | Posso Até Me Apaixonar | Posso Até Me Apaixonar - Ao Vivo | Zeca Pagodinho | Ao Vivo [IMPORT] | 0.947 | 0.1 s | same recording, rule misses it | A |
| 3 | Coração Em Desalinho | Coração Em Desalinho - Ao Vivo | Zeca Pagodinho | Ao Vivo [IMPORT] | 0.943 | 0.1 s | same recording, rule misses it | A |
| 4 | Feirinha da Pavuna/Luz do Repente/Bagaço da Laranja | Feirinha Da Pavuna / Luz Do Repente / Bagaço Da Laranja - Ao Vivo | Zeca Pagodinho | Ao Vivo [IMPORT] | 0.921 | 0.1 s | same recording, rule misses it | A and the slash (pattern B) |
| 5 | A Sombra Da Maldade | A Sombra Da Maldade (Ao Vivo) | Cidade Negra | Acústico MTV [Live] | 0.941 | 3.5 s | same recording, rule misses it | A, in brackets |
| 6 | Fato Consumado | Fato Consumado (Ao Vivo) | Djavan | Djavan Ao Vivo - Vol. 02 | 0.927 | 8.1 s | same recording, rule misses it | A |
| 7 | A Novidade (Live) | A novidade - Ao vivo | Gilberto Gil | Quanta Gente Veio Ver (Live) | 0.902 | 1.4 s | same recording, rule misses it | A, a marker on both sides |
| 8 | Trac Trac | Trac-Trac | Os Paralamas Do Sucesso | Arquivo II | 0.978 | 0.4 s | same recording, rule misses it | hyphen glued the words (B) |
| 9 | Big City Nights | Big City Nights (2015 - Remaster) | Scorpions | 20th Century Masters ... Best of Scorpions | 0.950 | 2.7 s | same recording, rule misses it | dash inside brackets (B) |
| 10 | Flight Of The Icarus | Flight of Icarus - 2015 Remaster | Iron Maiden | Piece Of Mind | 0.960 | 0.5 s | same recording, rule misses it | spelling, no rule |
| 11 | Foxy Lady | Foxey Lady | Jimi Hendrix | Are You Experienced? | 0.977 | 0.6 s | same recording, rule misses it | spelling, no rule |
| 12 | Evenflow | Even Flow | Pearl Jam | Ten | 0.978 | 1.1 s | same recording, rule misses it | spelling, no rule |
| 13 | Can't Stop Loving You | Can't Stop Lovin' You | Van Halen | The Best Of Van Halen, Vol. I | 0.990 | 1.0 s | same recording, rule misses it | spelling, no rule |
| 14 | Meu Bem-Querer | Meu Bem Querer | Djavan | Djavan Ao Vivo - Vol. 02 | 0.986 | 51.2 s | same title, another recording | B gives a name match, duration rejects it |
| 15 | Run To The Hilss | Run to the Hills - 2015 Remaster | Iron Maiden | A Real Dead One | 0.975 | 4.1 s | same title, another recording | spelling; also a live album without a live word |
| 16 | Breaking The Law (Live) | Breaking the Law | Judas Priest | Living After Midnight | 0.952 | 9.6 s | same title, another recording | only the name says live; inside 10 s |
| 17 | Bichos Escrotos (Vinheta) | Bichos escrotos | Titãs | Acústico | 0.930 | 90.2 s | same title, another recording | a "vinheta" is a short fragment |
| 18 | The Seeker | The Seeker - Edit | The Who | My Generation - The Very Best Of The Who | 0.933 | 14.3 s | same title, another recording | an edit stays in the key |
| 19 | O Que Será (À Flor Da Terra) | O Que Será (A Flor Da Pele) | Chico Buarque | Minha Historia | 0.945 | 80.1 s | another song | similarity is not identity (pattern C) |
| 20 | Tudo Igual | Tudo azul | Lulu Santos | Lulu Santos - RCA 100 Anos De Música - Álbum 02 | 0.913 | 58.0 s | another song | C |

**Pattern A: a live marker at the end of the Spotify name, a live Chinook album. Rule changed.**
- 12 Zeca Pagodinho tracks from *Ao Vivo [IMPORT]* match "... - Ao Vivo" on Spotify *Zeca Pagodinho Ao Vivo*, most of them 0.1 s apart. Djavan *Ao Vivo* (11), Cidade Negra and Os Paralamas *Acústico*, Titãs and Gilberto Gil show the same thing, with " - Ao Vivo", "(Ao Vivo)" or "(Live)".
- The live marker was in the key so that a live track would never match a studio one. Gate 2 now does that job, so the marker can leave the key **on condition** that it is kept as a flag. Three changes go together:
  1. `track_name_key` removes a bare live marker at the end of the name (point 1);
  2. `track_name_is_live` reads the end of the track name on **both** sides, and gate 2 uses it next to the album title (point 5). Without this, "Breaking The Law (Live)" (#16, 9.6 s) would be accepted against the studio track;
  3. `int_spotify_lookup` keeps `is_live` in its grain, and `int_track_matched` prefers the candidate with the same live flag (point 2). Without this, the studio "Daughter" on *Vs.* lost its accepted match to the more popular "Daughter - Live".
- Only a bare marker is removed. "(Ao Vivo II)" or "- Live in Wacken 2017" stay in the key: a smaller correct number.

**Pattern B: names with a dash. Rule changed (two places).**
- The punctuation rule **deleted** the hyphen, so "Trac-Trac" became "tractrac" and "Meu Bem-Querer" became "meu bemquerer", while the other side had "trac trac" and "meu bem querer". The slash in "Pavuna/Luz" did the same. Now every punctuation sign becomes a space; only apostrophes are still deleted, so "Can't" stays equal to "Cant". This rule gave a name match to "Meu Bem-Querer" (#14), and duration correctly rejected it: the live Chinook track is 51 s from the studio one.
- The suffix rule cut at the last " - " even inside brackets: "Big City Nights (2015 - Remaster)" became "big city nights (2015", and the key "big city nights 2015". Now a version suffix in brackets is checked first, and a " - " suffix must contain no brackets. Gains: "Big City Nights", Black Sabbath "N.I.B.", Mötley Crüe "Dr. Feelgood". Removing `feat.` now runs before the suffix rule, so "Song - Remastered (feat. X)" ends in its suffix again.

**Pattern C: very similar, another song. No rule.**
- "O Que Será (À Flor Da Terra)" and "O Que Será (A Flor Da Pele)" score 0.945 and are two different songs by Chico Buarque (80 s apart). Jaro-Winkler gives extra weight to a common beginning, and titles of one artist often share one ("O Que Será (...)", "Tudo ...").
- The other way round, "Vai Adiar" against "Vai Vadiar" (0.980) looks like another song but is most likely a Chinook spelling error: Spotify has "Vai Vadiar - Ao Vivo" on *Zeca Pagodinho Ao Vivo*.
- So similarity says nothing reliable in either direction. It is used only to find candidates for review, never to match.

**Spelling errors: no rule.** "Run To The Hilss", "Flight Of The Icarus", "Foxey Lady", "Evenflow", "Lovin'". Each would need its own rule, which is a lookup table, not normalization. "Run To The Hilss" (#15) shows a second reason: it comes from *A Real Dead One*, a live album without a live word (point 5, limitation), so fixing the spelling would accept a wrong pair 4.1 s apart.

**Result.** Name matches 434 → 483, accepted 328 → 363 (242 → 243 exact, 86 → 120 normalized). No accepted match was lost, and no name match was lost.

| Cause | Newly accepted | Tracks |
|---|---|---|
| A: live marker | 30 | Zeca Pagodinho 12 (Chico Não Vai na Corimba, Coração Em Desalinho, Faixa Amarela, Feirinha da Pavuna..., Minha Fé, Não Sou Mais Disso, Posso Até Me Apaixonar, Rugas, Sem Essa de Malandro Agulha, Seu Balancê, Verdade, Vivo Isolado Do Mundo); Djavan 11 (A Carta, Amar É Tudo, Azul, Boa Noite, Cigano, Fato Consumado, Lilás, Nem Um Dia, Pétala, Serrado, Álibi); Os Paralamas 3 (Caleidoscópio, Tendo A Lua, Uns Dias); Cidade Negra 2 (A Sombra Da Maldade, Girassol); Gilberto Gil "A Novidade (Live)"; Titãs "Marvin" |
| B: hyphen as a space | 1 | Os Paralamas "Trac Trac" (Feirinha da Pavuna needed both A and B, counted under A) |
| B: suffix in brackets | 3 | Black Sabbath "N.I.B.", Scorpions "Big City Nights", Mötley Crüe "Dr. Feelgood" |
| `is_live` in the lookup grain | 1 | Nirvana "On A Plain" |

7 of the 35 were already name matches that the gates had rejected (Pétala, Caleidoscópio and On A Plain by duration; Uns Dias, Seu Balancê, Minha Fé, Chico Não Vai na Corimba as live against studio): they now get the live or studio release that fits. 49 tracks got a name match for the first time: 28 are accepted, and 21 are rejected by the gates (16 by duration, 5 as live against studio), for example "Pais E Filhos", "Breaking The Law (Live)" and "Meu Bem-Querer".

The cases are in `check_name_keys` (cases 12 and 28 to 43), added before the macro changed: 10 of them failed with the old macro. Case 44 ("Tren al Sur (En Vivo)") came with the fix of the live word list (point 5); 44 cases in total.

### Output and tests
- **`dim_track_spotify`**: 3,503 rows, `int_track_matched` joined to `int_spotify_tracks` for the Spotify attributes. Built: 363 rows with `popularity`, 3,140 without, 120 of them name matches rejected by a gate. The attributes are NULL when `is_matched = false`, and so is `spotify_track_id`, so nobody joins a rejected release (another recording) by accident; `int_track_matched` keeps the rejected id for the audit. Tests: `equal_rowcount` with `dim_track`, `track_id` unique with a relationship to `dim_track`, `(popularity is not null) = is_matched`, the same for `spotify_track_id`, and `popularity` between 0 and 100.
- **What `popularity` means.** Spotify's 0-100 score of the one release the lookup picked, at the moment the public dataset was exported (the maximum over the release's genre rows). It describes the release on Spotify on that date, not the recording over time and not Chinook sales. It is a plain type 1 attribute because the snapshot is one-off and never reloaded, so there is no history to keep. It must never be used to explain 2009-2013 revenue. If the file were loaded every day, popularity would belong in a fact table with one row per track per day, not in SCD2: a value that changes daily would add a new version of every track on every load.
- Several Chinook tracks may share one Spotify track (8 Spotify tracks among the 363 accepted matches). Grain stays per Chinook track, and money is never joined through it, so this cannot fan out revenue.
- **Tests:**
  - `int_track_matched.track_id` unique, and `equal_rowcount` with `stg_tracks` (3,503). `stg_tracks`, not `dim_track`: an intermediate model does not depend on a mart, so the Chinook side is built from the staging models.
  - `spotify_track_id` has a relationship to `int_spotify_tracks` where it is not NULL.
  - `match_method` is `accepted_values` (`exact`, `normalized`) and is NULL exactly when `is_matched = false`.
  - **Every method is used:** a singular test fails when `exact` or `normalized` has no row. `accepted_values` only forbids other values, so it passes when one disappears. With the method order reversed, all 243 exact matches become normalized, and only this test fails.
  - **The gates, checked on the result:** for every row with `is_matched = true`, `duration_diff_ms <= 10,000` and `chinook_is_live = spotify_is_live` (two `expression_is_true`, written as `not is_matched or coalesce(..., false)` so that unmatched rows with NULLs pass and a NULL on an accepted row fails). With the duration gate removed from the model, 49 rows fail; with the live gate removed, 27. The rate band sees neither (412 and 390 accepted, inside 290 to 440), and it is not meant to: these two tests are.
  - No empty key on either side.
  - `int_spotify_track_artists.artist_name` never contains `;`. A split on the wrong separator (`,`) passes every other test; this one fails with 22,615 rows.
  - **Match rate, measured twice.** 100% is impossible here: Chinook also holds TV episodes (Lost, The Office, Battlestar Galactica), classical music and other tracks that Spotify's 114,000 rows do not have. The gates of point 5 also hide join errors. If both keys became constant, every track would match by name, but only 148 (4%) would pass the duration gate. If the join were always true and gave every track the same Spotify track, between 0 and 385 would pass, depending on that track's duration (median 201), which can fall inside a plausible range. (These two numbers were measured before the unmatched-pairs review.) So the rate is measured both before and after the gates:
    - **name match rate** = `is_matched OR rejected_reason IS NOT NULL` (today 483 of 3,503). This is the one that shows a broken key or join.
    - **accepted rate** = `is_matched` (today 363).
    - A singular test fails when either rate is 0% or 100%.
    - A warning band flags smaller drift: name matches 390 to 580, accepted 290 to 440, about 20% around today's values. The first band (350 to 520, 260 to 400) was set around 434 and 328; after the unmatched-pairs review 363 sat 37 below its top, so it was moved with the reviewed rule change. The band is moved only together with a reviewed rule change, never to silence a warning.

### Decisions (were open points)
1. **The goal is the same recording, not the same song.** A name match with a duration difference above 10 s is not a match (`is_matched = false`, `rejected_reason = 'duration'`). This was "stay matched, flagged" in the first draft. That contradicted the goal, because the flagged rows would carry another recording's attributes.
2. **Only `remaster(ed)`, `mono` and `stereo` are removed** as suffixes. Every other version word names another recording and stays in the key.
3. **Live on one side only is not a match** (gate 2, 27 pairs). Live albums without a live word in the title stay a known limitation (at least 4 accepted pairs, from *A Real Dead One* and *Rock In Rio*).
4. **Dedup stays before the join**, as the plan requires, once per live flag. That loses 1 track ("Paint It Black") whose fitting release was not the one picked.
5. **A bare live marker leaves the key and becomes a flag** (unmatched-pairs review, below). Gate 2 compares that flag, so live and studio stay apart.
6. **Punctuation becomes a space, apostrophes are deleted, and a version suffix can be in brackets** (unmatched-pairs review, below).
7. **No similarity matching, no spelling rules.** `jaro_winkler_similarity` is used only to review near misses (`analyses/unmatched_pairs.sql`), never to match.
