# dbt

The role of dbt in this project is to transform raw World Bank and UNHCR data in Snowflake into a tested star schema and five analytics marts. The design, conventions and known limitations are described in [`docs/transformation.md`](../docs/transformation.md). This document, on the other hand, focuses on the dbt setup, commands and directory layout.

## Setup

1. Install dbt in a virtual environment with `pip install dbt==2.0.14`, the version the Airflow image installs, so local and orchestrated builds behave the same (see [`docs/setup.md`](../docs/setup.md#2-local-environment)). Package dependencies are installed with `dbt deps` and are pinned in `package-lock.yml`, which is committed.
2. Copy `.env.example` to `.env` and fill in the `DBT_*` variables. The `.env` file is never committed. dbt uses its own service user with key-pair authentication, so it can never run as the admin user, and the private key stays outside the repository.
3. Load the variables into your session with `.\load_env.ps1` before running dbt.
4. `profiles.yml` in this folder reads everything from the environment, so it holds no credentials.

## Commands

Run from this folder, with the environment loaded.

| Task | Command |
|---|---|
| Install packages | `dbt deps` |
| Load the seeds | `dbt seed --target dev` |
| Build everything (models and tests) | `dbt build --target dev` |
| Build one model and its tests | `dbt build --target dev -s <model>` |
| Build a model and everything upstream | `dbt build --target dev -s +<model>` |
| Check how fresh the raw data is | `dbt source freshness` |
| Generate the documentation site | `dbt docs generate`, then `dbt docs serve` |

The dev target builds into your own schema and reads the production raw tables. Production builds use `--target prod` and are meant to be run by the orchestrator, not by hand.

## Layout

| Folder | Contents |
|---|---|
| `models/staging` | Views over the raw tables, plus `_sources.yml` with freshness thresholds |
| `models/intermediate` | Latest-record models and the country crosswalk |
| `models/marts` | Dimensions, facts and the five analytics marts |
| `models/docs.md` | Shared documentation blocks used in descriptions |
| `seeds` | Country map, indicator themes and population types |
| `macros` | `latest` (newest row per key) and `generate_schema_name` |
| `tests` | Singular tests |

Model file names start with `stg_`, `int_`, `dim_`, `fct_` or `mart_`, which is how the layers are told apart in the generated diagrams and in the description check.

## Entity relationship diagrams

`scripts/make_erds.ps1` regenerates the diagrams in `docs/erd/` from the `relationships` tests. It needs `dbterd` (`pip install dbterd`), the `d2` command-line tool for SVG output, and all models built in the dev target. `scripts/check_descriptions.py` lists models and columns that have no description, and fails if a mart has any.

## Seeds

- `indicator_theme.csv` is generated from `config/indicators.yml` of the extractor. Regenerate it when an indicator is added or removed.
- `country_map.csv` is edited by hand. UNHCR codes and ISO codes are different systems and must never be mixed. See the design document.