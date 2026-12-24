# Transformation layer

This document describes how raw World Bank and UNHCR data becomes the tables that the dashboard reads. The transformation is a dbt project in `dbt/`, running on Snowflake. How to run it is in [`dbt/README.md`](../dbt/README.md). Column-level documentation lives in dbt itself (`dbt docs generate`), and this document covers primarily the design.

## 1. Architecture

Data moves through five layers. Each layer has one job, and rules that belong to one layer are not repeated in another.

```
raw  ->  staging  ->  intermediate  ->  marts: core  ->  marts: analytics
```

| Layer | Schema | Purpose | Materialization |
|---|---|---|---|
| **Raw** | `socio_prod.raw` | Six tables, one row per JSON page file from S3, loaded by Snowflake with the file name and load time. | Table, loaded by Snowflake and not built by dbt |
| **Staging** | `socio_prod.staging` | One model per raw table. Flatten the JSON, cast types, rename, trim, turn blank strings into NULL. | View |
| **Intermediate** | `socio_prod.intermediate` | Resolve which row is current ("latest") and which entity is which (country crosswalk). | Table |
| **Marts: core** | `socio_prod.marts` | Star schema. Dimensions and facts at the lowest useful grain. | Table |
| **Marts: analytics** | `socio_prod.marts` | Wide denormalised tables shaped for one question each. This is what the dashboard reads. | Table |

In production each layer is built into its own schema. In development, dbt builds every model into the developer's own schema, and the sources still read the production raw tables, so there is no second raw layer to keep in sync.

### Entity relationship diagrams (ERD)

Generated from the `relationships` tests with `dbterd`, by `scripts/make_erds.ps1`.

| Layer | Diagram |
|---|---|
| Staging | ![Staging ERD](erd/staging.svg) |
| Intermediate | ![Intermediate ERD](erd/intermediate.svg) |
| Marts: core | ![Core marts ERD](erd/marts_core.svg) |
| Marts: analytics | ![Analytics marts ERD](erd/marts_analytics.svg) |

The dbt documentation site shows the lineage between models (`dbt docs generate`, then `dbt docs serve`).

## 2. Conventions

- **Model prefixes.** Every model has a short prefix made of the first letters of the words in its name, without `stg_` or `int_` (but with `dim_`, `fct_` and `mart_`). Examples: `stg_worldbank__indicator_values` is `wiv`, `int_country_crosswalk` is `cc`, `dim_country` is `dc`, `mart_inequality_trends` is `mit`.

- **Every column carries its model's prefix,** including metadata columns, so joins with `SELECT *` never produce name clashes.

- **Keys:**
    - `<prefix>_nk` is the **natural key**. A single column is used as is, and a composite key joins its columns with an underscore. It never contains the extraction date.
    - `<prefix>_sk` is the **surrogate key**, generated with `dbt_utils.generate_surrogate_key`. In staging and intermediate models it hashes the natural key together with the extraction date, because those models hold every extraction. In marts it hashes the natural key alone, because a mart holds one current row per key.
- Foreign keys in facts are named `<fact prefix>_<dimension prefix>_sk`, for example `fia_dc_sk`, or `fdf_origin_dc_sk` where one dimension plays two roles.

- **Metadata.** Staging and intermediate models keep the extraction date and load time. Core dimensions carry none. Facts keep both, and analytics marts carry one `*_data_as_of` column so the dashboard can show how current the data is. The raw file name stops at staging and never reaches a mart.

- **SQL style.** Keywords are uppercase in models (enforced by sqlfluff before every commit). Every model is a chain of CTEs with the following general convention: input CTEs named by prefix (`src` only for dbt sources in staging), then `t1`, `t2` and so on, then `final`, and the file ends with `SELECT * FROM final`.

- **Schemas.** A macro (`generate_schema_name`) sends models to the exact custom schema in production and to the developer's schema everywhere else.

## 3. Model catalogue

### Staging

| Model | Prefix | Grain | Purpose |
|---|---|---|---|
| `stg_worldbank__indicator_values` | `wiv` | indicator, country and year, per extraction | Observed values of the World Bank indicators, the source of all socioeconomic measures. |
| `stg_worldbank__indicator_definitions` | `wid` | indicator, per extraction | Indicator names, units and source descriptions. |
| `stg_worldbank__countries` | `wc` | country or aggregate, per extraction | Country list with region and income classification. Aggregates are included here. |
| `stg_worldbank__income_levels` | `wil` | income level, per extraction | Lookup of income level codes and names. |
| `stg_unhcr__countries` | `uc` | UNHCR country code, per extraction | Country list with UNHCR codes and the ISO codes UNHCR reports. |
| `stg_unhcr__population` | `up` | year, country of origin and country of asylum, per extraction | Counts of refugees, asylum-seekers, displaced and stateless persons and other groups. |

### Seeds

| Seed | Prefix | Grain | Purpose |
|---|---|---|---|
| `country_map` | `cm` | country, territory or special entity | Master list of countries, territories and special entities, with ISO3 and UNHCR codes and one region taxonomy. |
| `indicator_theme` | `it` | indicator | Theme of each indicator, generated from the extractor config. |
| `population_type` | `pt` | population category | UNHCR population categories with a group and a forcibly-displaced flag. |

### Intermediate

| Model | Prefix | Grain | Purpose |
|---|---|---|---|
| `int_country_crosswalk` | `cc` | one row per seed row | Joins the seed to the latest World Bank and UNHCR country records and flags what was found. |
| `int_indicator_values_latest` | `ivl` | indicator, country, year | Newest value per key, empty values dropped. |
| `int_population_latest` | `pl` | year, origin, asylum | Newest figures per key. |

### Marts: core

| Model | Prefix | Grain | Purpose |
|---|---|---|---|
| `dim_country` | `dc` | country, territory or special entity | Countries with region and income level. |
| `dim_indicator` | `di` | indicator | World Bank indicators with theme and description. |
| `dim_date` | `dd` | calendar day | Calendar. Annual facts use 1 January. |
| `dim_population_type` | `dpt` | population category | UNHCR categories with a displaced flag. |
| `fct_indicator_annual` | `fia` | country, indicator, year | Current indicator values. |
| `fct_displacement_flows` | `fdf` | year, origin, asylum, population type | Persons per origin, asylum country and type. |

### Marts: analytics

| Model | Prefix | Grain | Purpose |
|---|---|---|---|
| `mart_country_socioeconomic_profile` | `mcsp` | country, year | What does a country look like in a given year? |
| `mart_displacement_vs_poverty` | `mdvp` | country, year | Do poorer or more unequal countries produce more displaced people? |
| `mart_origin_country_conditions` | `mocc` | origin, asylum, year | What are conditions like in the countries people flee from? |
| `mart_inequality_trends` | `mit` | country, indicator, year | How has inequality changed over time? |
| `mart_data_coverage` | `mdc` | country, indicator | How complete is each indicator for each country? |

## 4. Key design decisions

- **The country seed is the master list.** World Bank data mixes countries with regional and income-group aggregates, and UNHCR uses its own country codes. Instead of detecting aggregates by pattern, the project defines the countries it cares about in `country_map`, and everything else drops out in the marts by joining to `dim_country`. Staging does not filter anything.

- **UNHCR codes are not ISO codes.** Some collide with ISO codes for a different country (for example UNHCR `CHI` is China, ISO `CHI` is the Channel Islands). The two code systems are therefore never compared. World Bank data joins on ISO3, UNHCR data joins on the UNHCR code, and the seed holds both for each country. UNHCR also reports some entities that are not countries (unknown and stateless origin). They are kept in `dim_country` with `dc_is_special` set, so UNHCR totals stay complete, and they are excluded from country comparisons.

- **"Latest" means newest row per natural key.** The extractor runs weekly and each extraction contains the full history, so staging holds a copy of every record for every extraction. A `latest` macro keeps the newest row per natural key, not the rows of the newest extraction day, so one failed extraction cannot make records disappear.

- **Empty values are dropped after taking the latest.** If the newest extraction has no value for a record, an older value is not resurrected. The newest extraction decides.

- **Natural keys never include dates,** which is what makes "latest per key" possible. The extraction date is part of the surrogate key in staging and intermediate models only.

- **Annual facts point to 1 January.** All facts are annual, and `dim_date` has one row per day. Facts reference the row of 1 January of their year, which avoids joining a year to 365 rows.

- **Empty is not zero.** A country with no UNHCR figure is not assumed to have zero refugees. Counts are only zero when the source says zero.

- **What counts as displaced** is defined once, in `dim_population_type`. Cross-border displaced persons are refugees plus asylum-seekers who are outside their country of origin. Internally displaced persons are reported separately. Returned refugees, stateless persons and host communities are never added to a displacement total.

- **Rows are matched by year, from 2000.** The World Bank extraction starts in 2000, so every analytics mart starts there too, so all rows have the same potential coverage.

- **Coverage is a mart.** `mart_data_coverage` crosses every real World Bank country with every indicator and counts the years with a value between 2000 and the latest year published for that indicator. The cross join keeps countries with no data as rows with zero years, because a plain aggregate over the fact table would drop exactly the cases that show how sparse the data is. UNHCR is not included: it reports counts every year, so the reliability question applies to the survey-based indicators.

- **Analytics marts are denormalised.** They carry readable names, not surrogate keys, so the dashboard needs no joins.

## 5. Data quality

Every model is tested on its keys: surrogate and natural keys are unique and not null, and the columns that define the grain are not null. On top of that:

- **Relationships.** Foreign keys in facts must exist in their dimension. In staging and intermediate models, relationships to reference data that can legitimately contain gaps (for example UNHCR codes that are not in the seed, or aggregates without an income level) are warnings, so they surface new data without stopping the build.
- **Value checks.** Counts are not negative, rates per 100,000 inhabitants are at most 100,000, and inequality values stay between 0 and 100.
- **Row filters.** Models that filter rows state the filter as a test, for example that every row of `mart_displacement_vs_poverty` has both a displacement rate and a poverty or inequality measure.
- **Row counts.** `dim_indicator` and `dim_population_type` are compared with their seeds.
- **Seeds** have their own uniqueness and not-null tests.
- **Source freshness** is a separate monitor. `dbt source freshness` warns after 30 days and errors after 90 days without a load, and it does not block `dbt build`.
- **Custom tests.** Four singular tests in `dbt/tests/` check rules that span several models and cannot be written as a column test:
  - `assert_no_aggregates_in_country_marts`: no World Bank aggregate (region or income group, such as `WLD`) appears in `dim_country` or in any mart's country columns.
  - `assert_unhcr_codes_mapped_or_flagged`: every UNHCR country code that has data is either in the crosswalk to an ISO3 code or explicitly flagged as special, so a new code is surfaced instead of being silently dropped.
  - `assert_indicator_values_in_plausible_range`: every value in `fct_indicator_annual` lies within a plausible range for its indicator (for example 0 to 100 for percentages), and every indicator has a range defined. The ranges are listed in the test itself.
  - `assert_data_coverage_has_full_grid`: `mart_data_coverage` has exactly one row per real World Bank country and indicator, so a country with no data cannot disappear from the mart.

  A singular test returns the rows that break the rule, so it passes when it returns no rows. In the Airflow DAG they run together in a final `data_quality` task, after all models are built.

## 6. Known limitations

- **No revision tracking.** A revised value overwrites the earlier one. Staging keeps the history, and tracking revisions with SCD Type 2 is planned for a later release.
- **Country attributes are not versioned.** `dim_country` shows current attributes only. A country that changes income group is shown with its current group for all years. Versioning is planned for a later release.
- **Sparse indicators.** Poverty headcount and Gini exist for few country-years, and the migrant stock is published at multi-year intervals. Marts keep rows where any measure exists, so many cells are empty. `mart_data_coverage` measures how sparse each indicator is, and `mdc_years_with_data` should be read next to any chart of these indicators.
- **Same-year matching.** `mart_displacement_vs_poverty` compares displacement and poverty of the same year only.
- **Selection effect.** In `mart_displacement_vs_poverty`, countries without UNHCR origin figures are absent, not shown at zero, which can bias the picture toward countries that produce displaced people. The data shows association, not cause.
- **Poverty line change.** The World Bank redefined the international poverty line in June 2025, so poverty values from different update rounds are not comparable.
- **Excluded flows.** `mart_origin_country_conditions` leaves out flows from or to unknown and stateless entities, so its totals are lower than the cross-border totals in `fct_displacement_flows`.
- **Survey-based inequality.** Gini and income-share figures come from household surveys that differ between countries, so cross-country differences are indicative.