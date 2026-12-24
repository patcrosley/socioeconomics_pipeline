# Airflow

Airflow runs the pipeline end to end: it extracts the World Bank and UNHCR data to S3, loads it into the Snowflake RAW tables and builds the dbt project. It runs locally with the Astro CLI. The DAGs, the schedule and the design decisions are described in [`docs/orchestration.md`](../docs/orchestration.md). This document focuses on setup, commands and the directory layout.

## Setup

1. Install Docker Desktop (with WSL2) and the Astro CLI: `winget install -e --id Astronomer.Astro`.
2. Put the credentials in your home folder, outside the repository:

   | Folder | Contents |
   |---|---|
   | `%USERPROFILE%\.aws` | `credentials` file with the profile of the `socio-extractor` user |
   | `%USERPROFILE%\.snowflake\airflow` | Only the private key of `svc_airflow` |
   | `%USERPROFILE%\.snowflake\dbt` | Only the private key of `svc_dbt` |

   Each key folder holds a single key, so a container can only see the key it needs. How the keys are created is described in [`docs/setup.md`](../docs/setup.md).
3. Copy `.env.example` to `.env` and fill in the values. The `.env` file is never committed.
4. Start Airflow from this folder: `astro dev start`. The first start builds the image, which takes a few minutes because dbt is installed into it. The UI opens at http://localhost:8080.
5. All DAGs start paused. Unpause them in the UI or with `astro dev run dags unpause <dag_id>`.

## Commands

Run from this folder.

| Task | Command |
|---|---|
| Start Airflow | `astro dev start` |
| Stop Airflow | `astro dev stop` |
| Rebuild the image and restart (after changing the Dockerfile, `requirements.txt` or `.env`) | `astro dev restart` |
| List the containers | `astro dev ps` |
| Open a shell in the scheduler container | `astro dev bash --scheduler` |
| Unpause a DAG | `astro dev run dags unpause <dag_id>` |
| Trigger a DAG | `astro dev run dags trigger <dag_id>` |
| Run the DAG tests | `astro dev pytest` |
| Check that the DAGs parse | `astro dev parse` |

To run the whole pipeline once, unpause all four DAGs and trigger `ingest_worldbank` and `ingest_unhcr`. `load_raw_to_snowflake` starts when both have finished, and `dbt_build` starts after the load. If the CLI cannot trigger a DAG, use the play button in the UI.

## Layout

| Path | Contents |
|---|---|
| `dags/` | The four DAGs |
| `tests/dags/` | The DAG integrity tests |
| `Dockerfile` | Astro Runtime image with `PYTHONPATH`, the dbt virtualenv and the dbt profile location |
| `requirements.txt` | Python packages for the DAGs: `boto3`, `pydantic-settings`, `snowflake-connector-python` |
| `docker-compose.override.yml` | Mounts of the repository folders and of the credential folders |
| `.env.example` | Names of the variables to put in `.env` |
| `.astro/` | Astro CLI configuration and its default DAG check, which `astro dev parse` uses |

## Mounts

The override file mounts folders into the scheduler and DAG processor containers, so the DAGs use the code in this repository without copying it into the image.

| Host folder | Container folder | Mode | Why |
|---|---|---|---|
| `extractors/` | `/usr/local/airflow/repo/extractors` | read-only | The DAGs import the extractor package |
| `config/` | `/usr/local/airflow/repo/config` | read-only | Indicator and dataset lists |
| `snowflake/load/` | `/usr/local/airflow/repo/snowflake/load` | read-only | The load script. `apply.py`, the admin tool, is not mounted |
| `dbt/` | `/usr/local/airflow/repo/dbt` | read-write | dbt writes `target/`, `logs/` and `dbt_packages/` here, all of them gitignored |
| `~/.aws` | `/usr/local/airflow/.aws` | read-only | AWS credentials for the extractors |
| `~/.snowflake/airflow` | `/usr/local/airflow/.snowflake` | read-only | Key of `svc_airflow` |
| `~/.snowflake/dbt` | `/usr/local/airflow/.snowflake-dbt` | read-only | Key of `svc_dbt` |

## Configuration

The variables in `.env` are listed in `.env.example`.

| Variable | Used by | Purpose |
|---|---|---|
| `AWS_PROFILE`, `RAW_BUCKET` | Extraction DAGs | Which AWS credentials to use and which bucket to write to |
| `SNOWFLAKE_ACCOUNT`, `SNOWFLAKE_USER`, `SNOWFLAKE_PRIVATE_KEY_PATH`, `SNOWFLAKE_PRIVATE_KEY_PASSPHRASE` | Load DAG, and the dbt profile (account only) | Connection of the loader user |
| `DBT_USER`, `DBT_PRIVATE_KEY_PATH`, `DBT_PRIVATE_KEY_PASSPHRASE`, `DBT_SCHEMA` | dbt DAG | Connection of the dbt user, read by `dbt/profiles.yml` |

The loader and dbt use different Snowflake users with different keys, so neither can run with the other's permissions. Nothing secret is stored in the image or in the repository.

## Tests

`tests/dags/test_dag_integrity.py` loads every DAG file and checks that:

- no file fails to import
- at least one DAG exists
- every DAG has an owner other than `airflow`, at least one tag, a description, `catchup=False` and at least one retry

Run it with `astro dev pytest`. Astro's default check in `.astro/test_dag_integrity_default.py` runs with `astro dev parse`. Keep both.
