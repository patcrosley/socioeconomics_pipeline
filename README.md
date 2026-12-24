# World Bank & UNHCR Socioeconomics Pipeline

An **end-to-end data pipeline** that brings together **World Bank** and **UNHCR** data via API to answer the following question:

> **How do poverty, inequality, and forced displacement relate across countries and over time, and how reliable is the underlying data?**

The pipeline extracts data from public **APIs**, stores it as raw JSON in **S3**, loads it into **Snowflake**, models it with **dbt**, and serves the results through a **Streamlit dashboard**, with **Airflow** orchestrating the whole data pipeline.

## Data sources

| Source | What it provides |
| --- | --- |
| [World Bank Indicators API](https://datahelpdesk.worldbank.org/knowledgebase/articles/889392) | Poverty and inequality indicators by country and year, plus country and indicator metadata |
| [UNHCR Refugee Data Finder API](https://api.unhcr.org/docs/refugee-statistics.html) | Forcibly displaced populations by country of origin and asylum, plus country metadata |

## Architecture

The conceptual view:

![Architecture](docs/img/architecture.png)

The same pipeline with its Snowflake layers, Airflow DAGs and the dashboard's data path:

```mermaid
flowchart LR
    wb["World Bank API"]
    un["UNHCR API"]
    ex["Python extractors<br/>ingest_worldbank, ingest_unhcr"]
    s3[("S3 raw bucket<br/>JSON files")]

    subgraph sf["Snowflake"]
        raw["RAW tables<br/>VARIANT + load metadata<br/>load_raw_to_snowflake"]
        subgraph dbt["dbt models: dbt_build"]
            direction TB
            stg["staging<br/>typed views"]
            int["intermediate<br/>latest per key, country crosswalk"]
            core["marts: core<br/>star schema"]
            ana["marts: analytics<br/>one table per question"]
            stg --> int --> core --> ana
        end
        raw --> dbt
    end

    csv["CSV snapshots"]
    app["Streamlit dashboard"]

    wb --> ex
    un --> ex
    ex --> s3
    s3 -->|COPY INTO| raw
    dbt -.->|manual download| csv --> app

    subgraph af["Airflow: weekly, each DAG starts when its input asset is updated"]
        d1["ingest_worldbank"]
        d2["ingest_unhcr"]
        d3["load_raw_to_snowflake"]
        d4["dbt_build"]
        d1 & d2 --> d3 --> d4
    end
```

- **Raw layer:** files land in S3 unchanged and are loaded into Snowflake as `VARIANT` payloads with load metadata (`_source_file`, `_extract_dt`, `_loaded_at`, …), so every row can be traced back to the file it came from.
- **Transformation:** dbt builds `staging` (cleaned, typed views), `intermediate` (the latest record per key and the country crosswalk) and `marts` (a star schema plus five analytics marts).
- **Orchestration:** four Airflow DAGs extract, load and build in sequence. Each DAG starts when the data it needs has been updated, and the two extraction DAGs run weekly.
- **Environments:** `socio_dev` (transient database, cheaper storage) and `socio_prod` (permanent database), built from the same scripts.
- **Access control:** separate roles for loading (`socio_loader`), transforming (`socio_transformer`) and reporting (`socio_reporter`), with key-pair-authenticated service users.
- **Cost control:** a single XS warehouse with 60-second auto-suspend and a monthly resource monitor that suspends it at its credit quota.

## Dashboard

A one-page Streamlit app with two charts: how displacement relates to poverty and inequality, and how complete the data behind that comparison is. It reads CSV snapshots of the analytics marts, so it keeps working after the Snowflake trial ends. See [`docs/dashboard.md`](docs/dashboard.md).

![Displacement versus poverty](docs/img/dashboard-displacement-vs-poverty.png)

![Data coverage](docs/img/dashboard-data-coverage.png)

## Documentation

Each part of the pipeline has a **design document** in [`docs/`](docs), which explains what was built and why, and a README next to the code, which explains how to run it.

### Architecture and setup

- [`docs/architecture.md`](docs/architecture.md): the overall design: data flow, AWS, Snowflake, dbt, security, environments, cost control and known limitations.
- [`docs/setup.md`](docs/setup.md): how to rebuild the project from scratch: prerequisites, key-pair authentication, AWS, Snowflake and dbt, with troubleshooting.

### Infrastructure

- [`infra/aws/README.md`](infra/aws/README.md): the CloudFormation stack for the raw bucket and the IAM access for Snowflake and the extractors, and how to deploy it.
- [`snowflake/README.md`](snowflake/README.md): the setup scripts for the warehouse, roles, databases, stages, raw tables and grants, and the `apply.py` tool that runs them.

### Extraction

- [`docs/extraction.md`](docs/extraction.md): what is extracted from each API, the S3 layout, error handling, re-runs and known limitations.
- [`extractors/README.md`](extractors/README.md): installing and running the Python extractors.

### Transformation

- [`docs/transformation.md`](docs/transformation.md): the dbt layers, naming conventions, the model catalogue, design decisions, data quality tests and limitations, with entity relationship diagrams.
- [`dbt/README.md`](dbt/README.md): the dbt setup, commands and directory layout.

### Orchestration

- [`docs/orchestration.md`](docs/orchestration.md): the four Airflow DAGs, how they trigger each other through assets, the weekly schedule, design decisions, failure handling and limitations.
- [`airflow/`](airflow): running Airflow locally with the Astro CLI, its credentials and mounts, and troubleshooting.

### Dashboard

- [`docs/dashboard.md`](docs/dashboard.md): what the two charts show, why the app reads CSV snapshots of the marts, how to interpret it, and limitations.
- [`dashboard/`](dashboard): running the Streamlit app and where its data snapshot comes from.

## Tech stack

| Area | Tools |
| --- | --- |
| Cloud storage & IAM | AWS S3, IAM, CloudFormation |
| Warehouse | Snowflake |
| Transformation | dbt (with `dbt_utils`) |
| Orchestration | Apache Airflow (Astro CLI, Docker) |
| Dashboard | Streamlit, Altair |
| Languages | Python, SQL (Jinja-templated), Powershell |
| Code quality | pre-commit, sqlfluff, cfn-lint, ruff |

## Repository layout

| Folder | Contents |
|---|---|
| [`extractors/`](extractors) | Python extractors that pull the World Bank and UNHCR APIs into S3 |
| [`infra/aws/`](infra/aws) | CloudFormation stack for the S3 bucket and IAM roles, plus a deploy script |
| [`snowflake/`](snowflake) | Idempotent setup scripts (warehouse, roles, databases, stages, raw tables, grants), `apply.py` and the load script |
| [`dbt/`](dbt) | dbt project: staging, intermediate and marts |
| [`airflow/`](airflow) | Airflow DAGs, tests and the local Astro setup |
| [`dashboard/`](dashboard) | Streamlit app that reads CSV snapshots of the analytics marts |
| [`scripts/`](scripts) | Helper scripts: ERD generation and the description check |
| [`config/`](config) | Shared pipeline configuration: the indicator and dataset lists |
| [`docs/`](docs) | Project documentation |

## Getting started

The full, step-by-step guide is [`docs/setup.md`](docs/setup.md). The short version:

### Prerequisites

- Python 3.11+
- AWS CLI, configured with credentials for the target account
- A Snowflake account and a user with key-pair authentication
- dbt (see [`dbt/README.md`](dbt/README.md) for the version and install)
- Docker Desktop and the Astro CLI, to run Airflow

### 1. Clone and install tooling

```powershell
git clone https://github.com/patcrosley/socioeconomics_pipeline.git
cd socioeconomics_pipeline
python -m venv .venv
.venv\Scripts\Activate.ps1
pip install pre-commit -r snowflake/requirements.txt
pre-commit install
```

### 2. Deploy the AWS infrastructure

```powershell
.\infra\aws\s3_and_iam_deploy.ps1
```

This creates the raw data bucket, a read role for Snowflake and a write policy for the extractors.

### 3. Set up Snowflake

```powershell
cd snowflake
copy .env.example .env    # then fill in your values
python apply.py dev       # all scripts, in order
python apply.py dev 05_stages_and_file_formats.sql   # or selected scripts only
```

The scripts are idempotent, so they can be re-run safely. Use `prod` instead of `dev` to build the production database.

> **Linking Snowflake and AWS:** after creating the storage integration (`04_storage_integration.sql`), run `DESC INTEGRATION socio_sf_s3` in Snowflake and pass the returned `STORAGE_AWS_IAM_USER_ARN` and `STORAGE_AWS_EXTERNAL_ID` to the CloudFormation stack (`SnowflakeIamUserArn`, `SnowflakeExternalId`), then redeploy it.

### 4. Set up dbt

```powershell
cd dbt
copy .env.example .env    # then fill in your values
.\load_env.ps1
dbt deps
dbt debug
```

### 5. Run the pipeline with Airflow

```powershell
cd airflow
copy .env.example .env    # then fill in your values
astro dev start
```

Unpause the four DAGs in the UI at http://localhost:8080 and trigger `ingest_worldbank` and `ingest_unhcr`. The load and the dbt build start by themselves. Credentials, mounts and commands are described in the [Airflow README](airflow).

### 6. Open the dashboard

```powershell
pip install -r dashboard/requirements.txt
streamlit run dashboard/app.py
```

The app reads the CSV files in `dashboard/data/`, so it needs no Snowflake connection.

## Development workflow

- **Branches.** `main` holds only released work and `dev` is the integration branch.
- **Tickets.** Each ticket gets a branch named `feature/NNN-short-description`, which is merged into `dev` through a pull request.
- **Releases.** Versions are numbered `X.Y.Z`:
  - `X` is a **major release**, for example a change that breaks how the project is set up or run.
  - `Y` is a **minor release** that adds features without breaking anything, for example 1.1.
  - `Z` is a **hotfix** that only fixes bugs.

  When `dev` has everything a release needs, a `release/X.Y.Z` branch is cut from it. Only small fixes go on that branch. It is merged into `main` through a pull request with a merge commit, the merge commit is tagged `vX.Y.Z`, the GitHub Release is created from the tag, and `main` is merged back into `dev`. Release branches are kept.
- **Hotfixes.** A bug in a released version is fixed on a `release/X.Y.Z` branch cut from the tag of that version (for example `release/1.0.1` from `v1.0.0`), released the same way, and merged back into `dev`.
- **Code quality.** pre-commit runs sqlfluff (SQL, including Jinja templates), cfn-lint (CloudFormation) and ruff (Python lint and format) on every commit. To run them on everything:

  ```powershell
  pre-commit run --all-files
  ```

## Roadmap

The project is built in milestones, each delivering one layer of the pipeline. All seven are part of release 1.0.0. Progress is tracked in the repository's milestones and pull requests.

1. **Project setup:** repository structure, code-quality tooling, AWS infrastructure, Snowflake environment and dbt project.
2. **Extraction:** Python extractors that pull World Bank and UNHCR data and write raw JSON to S3.
3. **Loading:** loading the S3 files into Snowflake's raw tables.
4. **Transformation:** dbt models from staging through marts, with tests and documentation.
5. **Orchestration:** Airflow DAGs that run extraction, loading and dbt on a schedule.
6. **Data quality:** checks on completeness, freshness and consistency across sources, to answer the "how reliable is the data" half of the question.
7. **Dashboard:** a dashboard that explores the relationships between poverty, inequality and displacement.

## Limitations

The full lists are in each design document. The ones that matter most when reading the results or running the project:

**The data**

- **Survey data is sparse.** Poverty and inequality figures come from household surveys, so most countries have values for only a few years, and the migrant stock is published at multi-year intervals. The coverage chart in the dashboard measures how sparse each indicator is.
- **Poverty values are not strictly comparable across update rounds.** The World Bank redefined the international poverty line in 2025.
- **The analysis shows association, not cause.** Only countries with a displacement figure and a poverty or inequality value in the same year are compared, and missing figures are never treated as zero.
- **UNHCR asylum applications and decisions are not modelled.** They can be extracted but are disabled.

**The model**

- **No history.** A revised value overwrites the earlier one, and `dim_country` shows current attributes only, so a country that changes income group shows its current group for all years. Both are planned for release 1.1.
- **Every run downloads the full history.** There is no change detection, so storage grows by one copy per run.

**The platform**

- **Snowflake trial.** The project runs on a trial account. After it ends the pipeline cannot be re-run without another account, the dashboard reads manually downloaded CSV snapshots, and the documentation and screenshots record a verified run.
- **Local and attended.** Airflow runs in Docker locally, and nothing runs if the laptop is off at the scheduled time. There are no failure alerts.
- **Single environment shortcuts.** One S3 bucket serves dev and prod, one warehouse serves all workloads, and a few account-specific values are hardcoded in the Snowflake scripts.

## Release 1.1

Planned for January 2027. Items that need Snowflake depend on a new account, because the current trial ends.

**Orchestration**

- A master DAG, `weekly_pipeline`, that owns the weekly schedule and starts the extraction DAGs.
- `dbt_build` rebuilt with Cosmos, so every model, test and seed is its own Airflow task instead of a `BashOperator` command.
- Failure alerts by email or chat.
- Airflow on an EC2 instance, so runs do not depend on local runs.

**Modelling**

- SCD Type 2 for `dim_country`, with a point-in-time join into a fact table.
- Revision tracking for indicator values.
- dbt contracts on the core marts and exposures for the dashboard.

**Data quality**

- A reconciliation test that rows dropped between the intermediate layer and the facts are only aggregates, and a minimum row count per indicator.
- Data contracts for the extractors, which validate API payloads before they are written to S3.

**Snowflake and dashboard**

- Dashboard snapshots exported by a Python script instead of a manual download.
- Snowflake features: a zero-copy clone for dev, a Time Travel demonstration and masking on the source-file columns.
- The dashboard hosted on Streamlit Community Cloud.