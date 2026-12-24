# Architecture

This document describes how the pipeline is built and why. For step-by-step instructions, see [setup.md](setup.md).

## Contents

1. [Overview](#1-overview)
2. [Data flow](#2-data-flow)
3. [AWS](#3-aws)
4. [Snowflake](#4-snowflake)
5. [dbt](#5-dbt)
6. [Security](#6-security)
7. [Environments](#7-environments)
8. [Cost control](#8-cost-control)
9. [Infrastructure as code](#9-infrastructure-as-code)
10. [Code quality](#10-code-quality)
11. [Known limitations](#11-known-limitations)

---

## 1. Overview

The pipeline follows an ELT pattern: data is extracted from public APIs, landed unchanged, loaded into the warehouse as-is, and only transformed inside the warehouse.

| Layer | Technology | Responsibility |
| --- | --- | --- |
| Extract | Python extractors | Call the World Bank and UNHCR APIs and write the responses to S3 as JSON |
| Land | AWS S3 | Keep an immutable, versioned copy of every extracted file |
| Load | Snowflake external stages + `COPY INTO` | Copy the files into raw tables without changing their content |
| Transform | dbt | Clean, join and model the raw data into analysis-ready marts |
| Serve | Streamlit dashboard | Present the analysis from CSV snapshots of the analytics marts |
| Orchestrate | Apache Airflow | Run extract → load → transform on a schedule |

Keeping raw data unchanged until it reaches the warehouse means every transformation can be re-run from the original files, and any value in a mart can be traced back to the API response it came from.

## 2. Data flow

1. **Extract.** An extractor requests one dataset from an API and writes the response to S3 under the source's prefix (`worldbank/` or `unhcr/`).
2. **Land.** S3 stores the file. Versioning keeps earlier copies if the same key is written again.
3. **Load.** `COPY INTO` reads new files through an external stage and inserts one row per file, which holds one API response page, into the matching raw table, together with load metadata. Staging flattens each page into one row per record.
4. **Transform.** dbt reads the raw tables and builds staging, intermediate and mart models.
5. **Serve.** The dashboard reads CSV snapshots of the analytics marts, downloaded by hand, so it needs no Snowflake connection (see [dashboard.md](dashboard.md)).

### Sources and raw tables

| Source | Raw table | Content |
| --- | --- | --- |
| World Bank | `worldbank_indicator_values` | Indicator values by country and year |
| World Bank | `worldbank_countries` | Country metadata (region, income group, …) |
| World Bank | `worldbank_income_levels` | Income level codes and names |
| World Bank | `worldbank_indicator_definitions` | Indicator metadata (name, unit, source, description) |
| UNHCR | `unhcr_population` | Forcibly displaced populations by origin and asylum country |
| UNHCR | `unhcr_countries` | Country metadata |

## 3. AWS

AWS is only used for storage and access control. All resources are defined in one CloudFormation stack, `infra/aws/s3_and_iam.yaml`.

### Raw bucket

The bucket name `socio-<env>-raw-<aws_account_id>-<region>` is globally unique without a random suffix, and it says what the bucket holds.

| Setting | Why |
| --- | --- |
| Versioning on | Overwriting or deleting a file doesn't lose data. Raw data is the only copy of what the API returned on a given day |
| Old versions expire after 30 days | Keeps versioning from growing storage costs without limit |
| Incomplete multipart uploads aborted after 7 days | Failed large uploads don't leave billable fragments behind |
| SSE-S3 encryption | Data is encrypted at rest at no extra cost or key management |
| All public access blocked | The bucket is only ever read by Snowflake and written by the extractors |
| `DeletionPolicy: Retain` | Deleting or replacing the stack never deletes the data |

Files are split by source into top-level prefixes, `worldbank/` and `unhcr/`. Each prefix has its own Snowflake stage, and permissions are granted per prefix.

### IAM

| Resource | Access | Why |
| --- | --- | --- |
| `SnowflakeReadRole` | Read and list the bucket | Assumed by Snowflake through the storage integration. Snowflake never holds AWS keys |
| `ExtractorWritePolicy` | `PutObject` on `worldbank/*` and `unhcr/*` only | The extractors can add files but can't read, delete or write elsewhere. It's a managed policy, so it can be attached to whichever identity runs the extractors (a local user now, Airflow later) |

## 4. Snowflake

### Objects

| Object | Name | Notes |
| --- | --- | --- |
| Warehouse | `socio_wh` | One XS warehouse shared by loading, dbt and the dashboard |
| Resource monitor | `socio_monitor` | Monthly credit quota on `socio_wh` |
| Databases | `socio_dev`, `socio_prod` | One per environment |
| Schemas | `raw`, `staging`, `intermediate`, `marts` | Same in both databases. The default `public` schema is dropped |
| Storage integration | `socio_sf_s3` | The link to the AWS read role, shared by both databases |
| File format | `raw.json_ff` | JSON, automatic decompression |
| Stages | `raw.s3_worldbank_stage`, `raw.s3_unhcr_stage` | One per source prefix |

### Schema layers

| Schema | Written by | Content |
| --- | --- | --- |
| `raw` | `COPY INTO` | Source data exactly as received |
| `staging` | dbt | One model per raw table: flattened, typed and renamed. Keeps every extraction |
| `intermediate` | dbt | The latest row per key, and the country crosswalk shared by several marts |
| `marts` | dbt | Analysis-ready tables read by the dashboard |

Each layer only reads from the one below it, and each role only has access to the layers it needs (see [Security](#6-security)).

### Raw table pattern

Every raw table has the same shape:

| Column | Type | Filled from |
| --- | --- | --- |
| `payload` | `VARIANT` | The JSON body of one page file, paging metadata included |
| `_source_file` | `VARCHAR` | `METADATA$FILENAME` |
| `_source_row_number` | `NUMBER` | `METADATA$FILE_ROW_NUMBER` |
| `_extract_dt` | `DATE` | The extraction date, taken from the file path |
| `_file_last_modified` | `TIMESTAMP_NTZ` | `METADATA$FILE_LAST_MODIFIED` |
| `_loaded_at` | `TIMESTAMP_LTZ` | Default `CURRENT_TIMESTAMP()` |

Why:

- **`VARIANT` instead of typed columns.** A field the API adds, removes or renames doesn't break the load; changes are handled in staging, where they're visible and tested. Loading also stays the same for every source.
- **Metadata columns.** Every row can be traced to the page file it came from, and the load history shows when each extract arrived. This supports the second half of the research question (how reliable the data is): revisions between extracts can be detected by comparing the same record across `_extract_dt` values.
- **Append-only.** Raw tables are never updated or truncated. Staging keeps every extraction too, and the intermediate `*_latest` models pick the newest row per key (see [transformation.md](transformation.md#4-key-design-decisions)).

## 5. dbt

The dbt project (`dbt/`, profile `socioeconomic`) owns all transformations.

| Folder | Materialisation | Why |
| --- | --- | --- |
| `models/staging` | view | Thin layer over raw; views are free to store and always current |
| `models/intermediate` | table | Picking the latest row per key scans every extraction held in staging; a table does that once per build instead of in every mart that reads it |
| `models/marts` | table | Queried by the dashboard; tables keep it fast and keep queries off the raw data |

The materialisations are defaults set in `dbt_project.yml`; individual models can override them (for example, an incremental model if a source grows large).

`dbt_utils` is installed for common tests and macros.

## 6. Security

### Authentication

All Snowflake users authenticate with RSA key pairs, never passwords. Service users are created with `TYPE = SERVICE`, so they can't log in interactively or with a password.

Snowflake reaches S3 through a storage integration. The IAM role's trust policy only accepts Snowflake's IAM user together with the integration's external ID, which prevents another Snowflake account from using the role (the "confused deputy" problem).

Secrets live in local, git-ignored `.env` files and key files. The repository only contains `.env.example` templates.

### Roles

Access is granted to roles, never directly to users. Each role matches one job:

| Role | Job | `raw` | `staging` / `intermediate` | `marts` |
| --- | --- | --- | --- | --- |
| `socio_loader` | Load files | read, insert | none | none |
| `socio_transformer` | Run dbt | read | create tables and views | create tables and views |
| `socio_reporter` | Dashboard | none | none | read |

| Service user | Roles |
| --- | --- |
| `svc_airflow` | `socio_loader`, `socio_transformer` (the second grant is unused: Airflow runs dbt as `svc_dbt`, see [Known limitations](#11-known-limitations)) |
| `svc_dbt` | `socio_transformer` |
| `svc_dashboard` | `socio_reporter` |

All three roles are granted to `SYSADMIN`, so objects they create stay manageable by the account's standard admin role hierarchy. Grants include `FUTURE` tables and views, so new objects are covered without re-running the grants.

Each setup script uses the least powerful system role that can do its job: `SECURITYADMIN` for roles and users, `SYSADMIN` for databases and objects, and `ACCOUNTADMIN` only for the resource monitor and the storage integration.

## 7. Environments

| | dev | prod |
| --- | --- | --- |
| Database | `socio_dev`, transient | `socio_prod`, permanent |
| Built by | `python apply.py dev` | `python apply.py prod` |
| dbt target | `dev`, personal schema prefix | `prod` |

- **Same scripts for both.** The SQL scripts are Jinja templates: `apply.py` sets `db` and `env`, so dev and prod can't drift apart.
- **Transient dev database.** Transient objects have no Fail-safe and at most one day of Time Travel, which makes them cheaper. Dev data can always be re-created; prod keeps full data protection.
- **Shared account-level objects.** The warehouse, roles, users and storage integration exist once and serve both databases. For a single-person project, separate copies would add cost and setup without adding safety.
- **Shared bucket.** Both databases read from the same S3 bucket. Raw files don't differ between environments, so extracting twice would only double the API calls and storage.

## 8. Cost control

| Measure | Effect |
| --- | --- |
| XS warehouse | The smallest size, 1 credit per hour while running |
| `AUTO_SUSPEND = 60`, `AUTO_RESUME = TRUE` | The warehouse stops after one idle minute and starts on the next query |
| `INITIALLY_SUSPENDED = TRUE` | Creating the warehouse doesn't start billing |
| Statement timeouts (30 min running, 10 min queued) | A runaway query can't burn credits for hours |
| Resource monitor, 10 credits per month | Notifies at 50% and 80%, suspends the warehouse at 100% (running queries finish) and at 110% (running queries are cancelled) |
| Transient dev database | No Fail-safe storage costs in dev |
| S3 lifecycle rules | Old file versions and failed uploads are cleaned up automatically |

## 9. Infrastructure as code

Everything that can be scripted is scripted and committed:

| Area | Tool | Re-runnable because |
| --- | --- | --- |
| AWS | CloudFormation | CloudFormation compares the template with the deployed stack and only applies the difference |
| Snowflake | Numbered SQL scripts run by `apply.py` | Each statement is idempotent (`IF NOT EXISTS`, `CREATE OR REPLACE` for stateless objects such as stages, `GRANT` is a no-op if already granted) |
| Transformations | dbt | dbt rebuilds models from source on every run |

The scripts are numbered so they run in dependency order (warehouse → roles → databases → integration → stages → tables → grants). `apply.py` can also run a subset, which is useful when changing a single script.

Stateful objects (databases, schemas, tables) use `IF NOT EXISTS`, so re-running never drops data. Stateless objects (file formats, stages) use `CREATE OR REPLACE`, so changes in the script are always applied.

## 10. Code quality

pre-commit runs a linter for every language in the repository before each commit:

| Language | Tool | Notable settings |
| --- | --- | --- |
| SQL | sqlfluff | Snowflake dialect; Jinja templater with lint-only values for `db` and `env`; upper-case keywords and functions, lower-case identifiers |
| CloudFormation | cfn-lint | Region `ap-southeast-1` |
| Python | ruff | Lint (pycodestyle, Pyflakes, import sorting, bugbear) and format; 120-character lines |

Work is done on `feature/NNN-*` branches and merged into `dev` through pull requests; `main` holds released work.

## 11. Known limitations

These are deliberate trade-offs or open items in release 1.0:

- **One bucket for dev and prod.** The bucket is named `socio-dev-raw-…` but also serves prod. Renaming it would mean migrating the data and re-creating the storage integration and stages.
- **Account-specific values in scripts.** The bucket name, IAM role ARN and the public keys of the three service users are hardcoded in the Snowflake scripts rather than read from `.env`.
- **Two-step AWS/Snowflake setup.** The IAM role's trust policy needs values that only exist after the storage integration is created, so the stack is deployed twice on a fresh setup.
- **One shared warehouse.** Loading, dbt and dashboard queries compete for the same XS warehouse. That's fine at this data volume; a separate warehouse per workload would isolate them if it becomes a bottleneck.
- **Unused transformer grant.** `svc_airflow` holds `socio_transformer`, but in Airflow dbt runs as `svc_dbt`, so the grant could be revoked in `02_roles_and_users.sql` to give the loader the least privilege it needs.
- **Manual key rotation.** The service users are created with `IF NOT EXISTS`, so a key changed in the script is not applied to an existing user. Rotating a key needs a manual `ALTER USER` step.
