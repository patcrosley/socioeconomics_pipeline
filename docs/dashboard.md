# Dashboard

This document describes what the dashboard shows and why it is built the way it is. How to run it and refresh its data is in [`dashboard/README.md`](../dashboard/README.md).

## 1. Purpose

The project asks how poverty, inequality and forced displacement relate across countries and over time, and how reliable the data behind that answer is. The dashboard is the last step of the pipeline and shows the two parts of that answer on one page:

- **Displacement versus poverty**: do poorer or more unequal countries produce more displaced people?
- **Data coverage**: how much of that comparison is actually backed by data?

The second chart matters as much as the first. Poverty and inequality figures come from household surveys, so most countries have values for only a few years, and a comparison built on them is weaker than a chart of it suggests.

## 2. Architecture

```
socio_prod.marts  ->  CSV snapshots  ->  Streamlit app
(Snowflake)           (dashboard/data)    (dashboard/app.py)
```

| Part | Role |
|---|---|
| **Analytics marts** | `mart_displacement_vs_poverty` and `mart_data_coverage` hold all the logic: which rows are compared, how coverage is counted, and which entities are excluded. |
| **CSV snapshots** | Two files in `dashboard/data/`, downloaded once by hand from those marts. |
| **Streamlit app** | Reads the CSV files, lets the reader pick a measure and a year, and draws two charts. |

The app contains no business logic. It filters rows and draws charts, so a number on the page can always be traced back to a column of a mart.

## 3. Key design decisions

- **The app reads CSV files, not Snowflake.** The Snowflake account is a trial that expires, and a dashboard that queries it would stop working. A snapshot keeps the app runnable by anyone who clones the repository, with no account, credentials or network access. The cost is that the data is a point in time and is refreshed by hand. The page shows the date of the data it was built from.

- **Only analytics marts are used.** The marts are denormalised and carry readable names, so the app needs no joins and no keys. The dashboard reads the same tables that the pipeline tests.

- **The snapshot carries no internal details.** The download queries select explicit columns, so a new mart column never reaches the repository by accident. The marts hold no file names or storage paths, and neither do the CSV files.

- **Charts are defined in one module.** `charts.py` holds the data preparation and the chart definitions, and `app.py` only arranges them. This keeps the page short and the charts easy to change.

## 4. The two charts

### Displacement versus poverty

![Displacement versus poverty](img/dashboard-displacement-vs-poverty.png)

A scatter plot with one point per country and year, coloured by region.

- **Axes.** The horizontal axis is a poverty or inequality measure of the reader's choice: poverty headcount, Gini index, or the income share of the richest 10 percent. The vertical axis is displaced persons per 100,000 inhabitants, which combines cross-border displaced persons originating from the country and internally displaced persons.
- **Log scale.** Displacement rates differ by several orders of magnitude between countries, and on a linear scale a few extreme countries would flatten everything else. Zero cannot be drawn on a log scale, so country-years with no displaced persons are left off, and the page states how many.
- **Same-year matching.** Each point compares displacement and poverty of the same year only, as in the mart.
- **Year selector.** Survey data is sparse, so a single year has few points. The selector opens on the year with the most points, and "All years" shows every country-year.

### Data coverage

![Data coverage](img/dashboard-data-coverage.png)

A heatmap of average coverage by region and indicator, with the percentage printed in each cell.

- **Meaning of a cell.** Coverage is the share of years since 2000 with a value, averaged over the countries of a region. A country with no value at all counts as zero, so the number reflects countries that are missing as well as years that are missing.
- **Layout.** Indicators are ordered from least to most complete, so the sparse survey indicators sit together on one side and the economic indicators, which are close to complete, on the other.
- **Caption.** The page also states how many countries have no poverty headcount value and no Gini value at all.

## 5. Interpretation

The page repeats three cautions next to the charts, because they decide how the first chart should be read:

- The charts show association, not cause. Many things drive displacement besides poverty.
- Poverty and inequality values exist only in survey years, and poverty values from different World Bank update rounds are not strictly comparable, because the international poverty line was redefined in 2025.
- Only countries with a displacement figure and a poverty or inequality value in the same year appear, and missing figures are not treated as zero. This can bias the picture toward countries that produce displaced people.

## 6. Limitations and next steps

- **The data is a snapshot.** It does not update when the pipeline runs. Refreshing it is a manual download, and the repository has no scheduled refresh.
- **No hosted version.** The app runs locally. Publishing it, for example on Streamlit Community Cloud, would work with the CSV files as they are.
- **A live version is possible.** With a permanent Snowflake account, the app could read the marts directly through a read-only service user, with the CSV loading replaced by a query. The charts would not change.