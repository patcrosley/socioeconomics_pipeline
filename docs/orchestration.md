# Orchestration

This document describes how Airflow runs the pipeline: the DAGs, how they trigger each other, the schedule and the main design decisions. How to start Airflow and run it is in [`airflow/README.md`](../airflow/README.md). The extraction, loading and transformation steps themselves are described in [`extraction.md`](extraction.md), [`architecture.md`](architecture.md) and [`transformation.md`](transformation.md).

The pipeline was run end to end through Airflow on 23 December 2026. The screenshots below come from that run.

## 1. Overview

Four DAGs make up the pipeline. They are not called by a master DAG in the current release. Each DAG declares the data it produces, and the next DAG starts when that data is updated. This is the Airflow asset lineage:

![Asset lineage of the four DAGs](img/airflow-asset-lineage.png)

| DAG | Starts | Does | Produces |
|---|---|---|---|
| `ingest_worldbank` | Weekly, Monday 09:00 Bangkok time, or manually | Extracts the indicator values, the country list, the income levels and the indicator definitions to S3 | `worldbank_raw` |
| `ingest_unhcr` | Weekly, Monday 09:00 Bangkok time, or manually | Extracts the UNHCR population statistics and the country list to S3 | `unhcr_raw` |
| `load_raw_to_snowflake` | When both `worldbank_raw` and `unhcr_raw` have been updated | Copies the new S3 files into the six Snowflake RAW tables | `snowflake_raw` |
| `dbt_build` | When `snowflake_raw` has been updated | Builds and tests the dbt project in prod, layer by layer | None |

## 2. DAGs

### ingest_worldbank

```
run_date + list_indicators ──┬──► extract_values (one per indicator) ──┐
                             └──► extract_metadata ────────────────────┴──► summarise
```

- `list_indicators` reads the enabled indicators from `config/indicators.yml` at run time. `extract_values` runs once per indicator, in parallel with at most three at a time, so adding an indicator to the file adds a task without changing the DAG.
- `extract_metadata` fetches the countries, the income levels and the definition of each indicator.
- Each mapped task is labelled with its indicator code in the Airflow UI.
- `summarise` checks that every indicator reported and then updates `worldbank_raw`.

![Mapped extraction tasks, one per indicator](img/airflow-ingest-worldbank-mapped.png)

### ingest_unhcr

The same shape with a list of datasets from `config/unhcr_datasets.yml` and no metadata task. Datasets run one at a time because `population` makes by far the most requests.

### load_raw_to_snowflake

```
list_tables ─► load[table] (six, at most three at a time) ─► summarise
```

Each task runs one `COPY INTO` for one RAW table. The statement skips files that Snowflake has already loaded, so retrying a task or running the DAG twice does not duplicate rows. `summarise` checks that all six tables reported and then updates `snowflake_raw`.

### dbt_build

![The dbt_build DAG](img/airflow-dbt-build.png)

Every task is a `BashOperator` that calls dbt with `--target prod`. The tasks build one layer each, together with the tests of that layer, so a failing test stops the next layer from being built and bad data does not reach the marts. Only one run of this DAG can be active at a time.

dbt runs in its own virtualenv in the image, so its packages cannot clash with Airflow's. Its connection is described in `dbt/profiles.yml` and reads the `DBT_*` variables.

## 3. Schedule

The two ingest DAGs run **weekly, on Monday at 09:00 Bangkok time**. The other two DAGs have no schedule of their own and follow through assets.

- **Why weekly.** The World Bank and UNHCR data change rarely, mostly once a year. A weekly extraction is enough to pick up updates, and it keeps the number of files in S3 small.
- **Why 09:00.** The extractors name their files with the UTC date (`extract_dt=YYYY-MM-DD`). 09:00 in Bangkok is 02:00 UTC on the same date, so the date in the file name equals the local date.
- **No catch-up.** `catchup` is off. If Airflow is not running at the scheduled time, that week is skipped and the next run takes the data.
- **Manual runs.** Trigger `ingest_worldbank` and `ingest_unhcr` at any time. The rest follows.

## 4. Re-runs and duplicates

The pipeline is safe to run again:

- The extractors write one set of files per `extract_dt`. A second run on the same date overwrites the same files with the same content, because keys and compression are deterministic.
- `COPY INTO` loads only files it has not seen, so identical files are not loaded again.
- A new date adds a new full copy of the data. dbt's staging layer keeps all of them and the intermediate layer takes the latest row per key, as described in [`transformation.md`](transformation.md).

## 5. Design decisions

- **Assets instead of a master DAG.** The DAGs depend on data, not on each other's names. A failure upstream simply means the next DAG does not start, and the lineage view shows the whole chain. The cost is that a run is not visible as one object.
- **One mapped task per item.** Indicators, datasets and tables are listed in config files or in the load script, and the DAGs map over those lists. Each item has its own retries and its own state in the UI.
- **Extraction and loading are separate DAGs.** S3 is the hand-over point, so extraction can be re-run without touching Snowflake and loading can be re-run without calling the APIs.
- **Layer-by-layer dbt builds.** A test failure in a lower layer stops the build before the upper layers are replaced. The tests that connect two layers (for example a staging model compared with a seed) are selected with `--indirect-selection buildable`, so they run when the later layer is built and not before the earlier object exists.
- **`BashOperator` for dbt.** It is the simplest way to run dbt and is enough here. A model-by-model graph in Airflow (Cosmos) is planned for a later release.
- **No file paths in return values or logs.** Tasks return only names and counts, because S3 paths contain the AWS account id.
- **Duplicated helper tasks.** `run_date` and the way the S3 client is built are repeated in the two ingest DAGs on purpose. They are a few lines each, and a shared module would complicate the image's import path.

## 6. Failure handling

- **Task failures.** A task that fails is retried (twice for extraction and loading, once for dbt, with a two-minute delay). If it still fails, it turns red in the grid, and the tasks after it are not run.
- **dbt.** dbt exits with an error when a model or an error-level test fails, so the task fails. Tests with severity `warn` only print a warning in the log.
- **Partial runs.** If one ingest DAG fails, the load does not start. When both succeed later, the load runs once.
- **Where to look.** Open the failed task and its log. dbt prints a line per node and a summary of errors at the end.
- **No alerts.** Nothing notifies anyone when a run fails. The state is visible only in the UI.

## 7. Credentials and security

| DAG | Identity | Access |
|---|---|---|
| Extraction | IAM user `socio-extractor` | `PutObject` on the `worldbank/` and `unhcr/` prefixes only |
| Load | Snowflake user `svc_airflow`, role `socio_loader` | Insert into and select from the RAW tables |
| dbt | Snowflake user `svc_dbt`, role `socio_transformer` | Read RAW, create tables and views in the transformation schemas |

- All Snowflake users authenticate with key pairs, never passwords. Private keys are kept outside the repository and mounted read-only. Each container path holds only the key it needs.
- The admin script `snowflake/apply.py` is not mounted into Airflow, so the orchestrator cannot change roles, grants or users.
- `.env` files, keys and `~/.aws` are never committed, and the image contains no credentials.

## 8. Testing

- **DAG integrity tests** (`airflow/tests/dags`) check that every DAG imports and follows the house rules: a real owner, tags, a description, no catch-up and retries.
- **End-to-end run** on 23 December 2026: both ingest DAGs triggered, the load and dbt DAGs started by themselves, and all tests passed.
- The extractors and the loader have no automated tests of their own beyond the extractor package's unit tests.

## 9. Limitations

- **Local only.** Airflow runs in Docker on a laptop. If the laptop or Docker is not running at 09:00 on a Monday, nothing runs that week. Release 1.1 moves Airflow to an EC2 instance, so the scheduled runs no longer depend on a laptop (see [Planned](#10-planned)).
- **Not built to run unattended.** There is no alerting, and the scheduled runs are expected to be rare.
- **Snowflake trial.** The project runs on a Snowflake trial account. After the trial ends the pipeline cannot be re-run without configuring another trial account, and this document and the screenshots record a verified run.
- **The freshness check is always green here.** `dbt_build` starts right after the load, so the data is always fresh at that moment. The check becomes useful only when it runs on its own schedule, independently of the load.
- **dbt writes into the repository folder.** The `dbt/` mount is writable, so dbt's output (`target/`, `logs/`, `dbt_packages/`, `.user.yml`) appears in the working copy. These files are gitignored and will not appear in Github.

## 10. Planned

- Run the model-by-model dbt graph with Cosmos.
- Failure alerts by email or chat.
- Airflow on an EC2 instance, so runs do not depend on a laptop.