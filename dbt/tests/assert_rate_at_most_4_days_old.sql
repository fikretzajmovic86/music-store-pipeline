-- The rate used for a day is at most 4 days old. The longest ECB gap is
-- Easter: no rate on Good Friday and Easter Monday, so the Monday uses the
-- Thursday's rate (4 days). A bigger gap means a missing raw month or a
-- broken join, not a holiday. Returns the offending days.
select date_day, rate_date
from {{ ref('int_rates_daily') }}
where {{ dbt.datediff("rate_date", "date_day", "day") }} > 4
