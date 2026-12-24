# Dashboard

A one-page Streamlit app with two charts: displacement versus poverty, and how complete the data is. It reads two CSV snapshots in `data/` and never connects to Snowflake, so it keeps working after the Snowflake trial account expires.

## Run it

From the repository root:

```powershell
pip install -r dashboard/requirements.txt
streamlit run dashboard/app.py
```

## Data snapshot

The Snowflake account is a trial account that will expire, so the CSV files in `data/` were downloaded once by hand from the production marts. There is no export script and no scheduled refresh. To refresh them while an account is available, run each query in Snowsight, download the result as CSV, and save it under the file name shown.

`data/mart_displacement_vs_poverty.csv`

```sql
select mdvp_country_iso3, mdvp_country_name, mdvp_region, mdvp_income_level_name, mdvp_year,
    mdvp_poverty_headcount_pct, mdvp_gini, mdvp_top10_income_share, mdvp_gdp_per_capita_ppp,
    mdvp_population, mdvp_refugees_originating, mdvp_idps, mdvp_refugees_originating_per_100k,
    mdvp_idps_per_100k, mdvp_displaced_per_100k, mdvp_data_as_of
from socio_prod.marts.mart_displacement_vs_poverty
order by mdvp_country_iso3, mdvp_year;
```

`data/mart_data_coverage.csv`

```sql
select mdc_country_iso3, mdc_country_name, mdc_region, mdc_income_level_name, mdc_indicator_code,
    mdc_indicator_name, mdc_theme, mdc_years_in_window, mdc_years_with_data, mdc_coverage_pct,
    mdc_first_year, mdc_last_year, mdc_years_since_last, mdc_data_as_of
from socio_prod.marts.mart_data_coverage
order by mdc_country_iso3, mdc_indicator_code;
```

The queries select explicit columns, so only mart columns are saved. They contain no file names, paths or identifiers. Keep the lowercase column names, because the charts use them.

## Screenshots

The README images in `docs/img/` are manual screenshots of the running app, so they need retaking if the data or layout changes.

## Files

| File | Purpose |
|---|---|
| `app.py` | The Streamlit page. |
| `charts.py` | Data preparation and chart definitions, used by the app. |
| `data/` | The CSV snapshots. |

## Reading the charts

- The scatter plot shows association, not cause. Only country-years with both a displacement figure and a poverty or inequality value appear, and zero cannot be drawn on a log scale.
- The heatmap shows the average share of years since 2000 with a value. Countries with no data count as zero, which is what makes the survey-based indicators look sparse.