# World Bank & UNHCR Socioeconomics Pipeline

An **end-to-end data pipeline** that brings together World Bank and UNHCR data via API to answer one question:

> **How do poverty, inequality, and forced displacement relate across countries and over time, and how reliable is the underlying data?**

The pipeline extracts data from public APIs, stores it as raw JSON in S3, loads it into Snowflake, models it with dbt, and serves the results through a dashboard, with Airflow orchestrating the whole flow.

## Data sources

| Source | What it provides |
| --- | --- |
| [World Bank Indicators API](https://datahelpdesk.worldbank.org/knowledgebase/articles/889392) | Poverty and inequality indicators by country and year, plus country and indicator metadata |
| [UNHCR Refugee Data Finder API](https://api.unhcr.org/docs/refugee-statistics.html) | Forcibly displaced populations by country of origin and asylum, plus country metadata |

## Architecture

![Architecture](docs/img/architecture.png)

- **Raw layer:** files land in S3 unchanged and are loaded into Snowflake as `VARIANT` payloads with load metadata (`_source_file`, `_extract_dt`, `_loaded_at`, …), so every row can be traced back to the file it came from.
- **Transformation:** dbt builds `staging` (cleaned, typed views), `intermediate` (joined and reshaped views) and `marts` (analysis-ready tables).
- **Environments:** `socio_dev` (transient database, cheaper storage) and `socio_prod` (permanent database), built from the same scripts.
- **Access control:** separate roles for loading (`socio_loader`), transforming (`socio_transformer`) and reporting (`socio_reporter`), with key-pair-authenticated service users.
- **Cost control:** a single XS warehouse with 60-second auto-suspend and a monthly resource monitor that suspends it at its credit quota.

## Tech stack

| Area | Tools |
| --- | --- |
| Cloud storage & IAM | AWS S3, IAM, CloudFormation |
| Warehouse | Snowflake |
| Transformation | dbt (with `dbt_utils`) |
| Orchestration | Apache Airflow |
| Languages | Python, SQL (Jinja-templated) |
| Code quality | pre-commit, sqlfluff, cfn-lint, ruff |

## Repository layout

| Folder | Contents |
|---|---|
| [`extractors/`](extractors) | Python extractors that pull the World Bank and UNHCR APIs into S3 |
| [`infra/aws/`](infra/aws) | CloudFormation stack for the S3 bucket and IAM roles, plus a deploy script |
| [`snowflake/`](snowflake) | Idempotent setup scripts (warehouse, roles, databases, stages, raw tables, grants) and `apply.py` |
| [`dbt/`](dbt) | dbt project: staging, intermediate and marts |
| [`airflow/`](airflow) | Airflow DAGs |
| [`dashboard/`](dashboard) | Dashboard app on top of the marts |
| [`scripts/`](scripts) | Helper scripts: scheduled daily extraction, ERD generation and the description check |
| [`config/`](config) | Shared pipeline configuration |
| [`docs/`](docs) | Project documentation |

## Getting started

### Prerequisites

- Python 3.11+
- AWS CLI, configured with credentials for the target account
- A Snowflake account and a user with key-pair authentication
- dbt with the Snowflake adapter (`dbt-snowflake`)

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

## Development workflow

- `main` holds released work and `dev` is the integration branch.
- Each ticket gets a branch named `feature/NNN-short-description`, which is merged into `dev` through a pull request.
- pre-commit runs sqlfluff (SQL, including Jinja templates), cfn-lint (CloudFormation) and ruff (Python lint and format) on every commit. To run them on everything:

  ```powershell
  pre-commit run --all-files
  ```

## Roadmap

The project is built in milestones, each delivering one layer of the pipeline. Progress is tracked in the repository's milestones and pull requests.

1. **Project setup:** repository structure, code-quality tooling, AWS infrastructure, Snowflake environment and dbt project.
2. **Extraction:** Python extractors that pull World Bank and UNHCR data and write raw JSON to S3.
3. **Loading:** loading the S3 files into Snowflake's raw tables.
4. **Transformation:** dbt models from staging through marts, with tests and documentation.
5. **Orchestration:** Airflow DAGs that run extraction, loading and dbt on a schedule.
6. **Data quality:** checks on completeness, freshness and consistency across sources, to answer the "how reliable is the data" half of the question.
7. **Dashboard:** a dashboard that explores the relationships between poverty, inequality and displacement.
