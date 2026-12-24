# snowflake

Scripts that build the project's Snowflake environment: warehouse, roles, users, databases, stages, raw tables and grants. Everything here is idempotent and can be re-run at any time.

For first-time setup, including key pairs and linking Snowflake to AWS, see [docs/setup.md](../docs/setup.md). For the reasoning behind the design, see [docs/architecture.md](../docs/architecture.md).

## Contents

| File | Purpose |
| --- | --- |
| `01_warehouse_and_monitor.sql` | Resource monitor `socio_monitor` and warehouse `socio_wh` |
| `02_roles_and_users.sql` | Roles `socio_loader`, `socio_transformer`, `socio_reporter` and service users `svc_airflow`, `svc_dbt`, `svc_dashboard` |
| `03_databases_schemas.sql` | Database `socio_<env>` with schemas `raw`, `staging`, `intermediate`, `marts` |
| `04_storage_integration.sql` | Storage integration `socio_sf_s3`, which lets Snowflake read the S3 bucket |
| `05_stages_and_file_formats.sql` | JSON file format and one external stage per source |
| `06_raw_tables.sql` | Raw tables for World Bank and UNHCR data |
| `07_grants.sql` | Access for the three roles |
| `apply.py` | Renders the scripts and runs them against dev or prod |
| `requirements.txt` | Python packages for `apply.py` |
| `.env.example` | Template for the connection settings in `.env` |

## The scripts

### 01_warehouse_and_monitor.sql

Runs as `ACCOUNTADMIN` and `SYSADMIN`. Account-level, shared by dev and prod.

- **`socio_monitor`**: 10 credits per month. It notifies at 50% and 80%, suspends the warehouse at 100% (running queries finish) and at 110% (running queries are cancelled).
- **`socio_wh`**: XS warehouse, suspends after 60 idle seconds and resumes on the next query. Statements time out after 30 minutes, or 10 minutes in the queue.

The warehouse is created with `IF NOT EXISTS` and then `ALTER`ed, so changing a setting in the script applies it to the existing warehouse too.

### 02_roles_and_users.sql

Runs as `SECURITYADMIN`. Account-level.

| Role | Purpose | Granted to |
| --- | --- | --- |
| `socio_loader` | `COPY INTO` the raw tables | `svc_airflow` |
| `socio_transformer` | Run dbt | `svc_airflow`, `svc_dbt` |
| `socio_reporter` | Read the marts | `svc_dashboard` |

All three roles are granted to `SYSADMIN` and to the admin user. The service users are `TYPE = SERVICE` and authenticate with key pairs only. The public keys of all three are set in the script when the users are created. Because the users use `IF NOT EXISTS`, changing a key later needs an `ALTER USER` (see [setup.md](../docs/setup.md#54-service-user-keys)).

### 03_databases_schemas.sql

Runs as `SYSADMIN`. Per environment.

Creates `socio_dev` or `socio_prod`. The dev database is `TRANSIENT` (no Fail-safe, cheaper storage); prod is permanent. The default `public` schema is dropped, and the four layer schemas are created.

### 04_storage_integration.sql

Runs as `ACCOUNTADMIN`. Account-level.

Creates `socio_sf_s3`, pointing to the IAM role from the [AWS stack](../infra/aws/README.md) and limited to the `worldbank/` and `unhcr/` prefixes of the raw bucket. `SYSADMIN` gets `USAGE` on it so it can create stages.

The integration is created with `IF NOT EXISTS` on purpose: re-creating it would give it a new AWS IAM user and external ID, and the AWS stack would have to be updated to match.

### 05_stages_and_file_formats.sql

Runs as `SYSADMIN`. Per environment, in the `raw` schema.

- **`json_ff`**: JSON with automatic decompression.
- **`s3_worldbank_stage`**, **`s3_unhcr_stage`**: external stages on the two bucket prefixes, using `socio_sf_s3` and `json_ff`.

These use `CREATE OR REPLACE` because they hold no data, so the script's current definition always wins.

### 06_raw_tables.sql

Runs as `SYSADMIN`. Per environment, in the `raw` schema.

| Table | Content |
| --- | --- |
| `worldbank_indicator_values` | Indicator values by country and year |
| `worldbank_countries` | Country metadata |
| `worldbank_income_levels` | Income level codes and names |
| `worldbank_indicator_definitions` | Indicator metadata |
| `unhcr_population` | Displaced populations by origin and asylum country |
| `unhcr_countries` | Country metadata |

Every table has the same columns: the JSON body of one page file in `payload` (`VARIANT`), one row per file, plus `_source_file`, `_source_row_number`, `_extract_dt`, `_file_last_modified` and `_loaded_at` for lineage. Tables use `IF NOT EXISTS`, so re-running the script never drops data. To change a table's structure, write an `ALTER TABLE` rather than editing the `CREATE`.

### 07_grants.sql

Runs as `SYSADMIN`. Per environment.

| Role | Warehouse | `raw` | `staging`, `intermediate`, `marts` |
| --- | --- | --- | --- |
| `socio_loader` | usage | select, insert | none |
| `socio_transformer` | usage | select | create tables and views; also `CREATE SCHEMA` on the database |
| `socio_reporter` | usage | none | select on `marts` only |

Grants cover `FUTURE` tables and views too, so new objects need no new grants.

## apply.py

`apply.py` renders the SQL scripts with Jinja and runs them in one Snowflake session.

### Setup

```powershell
pip install -r requirements.txt
copy .env.example .env    # then fill in your values
```

| Variable | Value |
| --- | --- |
| `SNOWFLAKE_ACCOUNT` | Account identifier, `<orgname>-<accountname>` |
| `SNOWFLAKE_USER` | Admin user with `ACCOUNTADMIN`, `SECURITYADMIN` and `SYSADMIN` |
| `SNOWFLAKE_PRIVATE_KEY_PATH` | Path to the user's private key (`~` is expanded) |
| `SNOWFLAKE_PRIVATE_KEY_PASSPHRASE` | Passphrase, or empty for an unencrypted key |

### Usage

```powershell
python apply.py dev                                      # all scripts, in order
python apply.py prod                                     # same, for prod
python apply.py dev 05_stages_and_file_formats.sql 06_raw_tables.sql   # selected scripts
```

| Argument | Meaning |
| --- | --- |
| `env` | `dev` or `prod`. Required |
| `files` | Optional. Scripts to run instead of all of them, in the order given. Paths are relative to the current directory |

Without `files`, it runs every file matching `NN_*.sql` in this folder, sorted by name, so the number prefix sets the order.

> PowerShell doesn't expand wildcards for Python, so `python apply.py dev 05_*.sql` fails there. Pass full file names, or expand the pattern yourself: `python apply.py dev (Get-ChildItem 05_*.sql)`. Wildcards work as expected in Git Bash.

### How it works

1. Loads `.env` into the environment.
2. Renders **all** selected scripts before connecting, so a template error stops the run before anything touches Snowflake.
3. Connects with key-pair authentication and prints the account, user and environment, so you can see where it's about to run.
4. Runs each script statement by statement and prints its name.
5. Prints `Yay! No errors.` when every script has run.

If a statement fails, the run stops there. Earlier statements have already been applied, since DDL commits immediately in Snowflake. Fix the script and run it again; idempotency makes that safe.

### Template variables

Every script is a Jinja template. Available variables:

| Variable | Value |
| --- | --- |
| `db` | `socio_dev` or `socio_prod` |
| `env` | `dev` or `prod` |
| Any variable in `.env` or the environment | e.g. `{{ RAW_BUCKET }}` |

Undefined variables are an error (`StrictUndefined`), so a typo fails loudly instead of rendering as an empty string.

Example from `03_databases_schemas.sql`:

```sql
CREATE {% if env == 'dev' %}TRANSIENT {% endif %}DATABASE IF NOT EXISTS {{ db }};
```

## Adding or changing a script

- **New script:** name it with the next free number (`08_*.sql`) so it runs after the objects it depends on. Start it with `USE ROLE` for the least powerful role that can do the work.
- **Keep it idempotent:** use `IF NOT EXISTS` for objects that hold data or state (databases, schemas, tables, users, integrations) and `CREATE OR REPLACE` for those that don't (stages, file formats).
- **New Jinja variable:** add a lint-only value for it under `[sqlfluff:templater:jinja:context]` in the root `.sqlfluff`, or sqlfluff will fail to render the file. Add it to `.env.example` if it comes from `.env`.
- **Lint:** `pre-commit run sqlfluff-lint --files snowflake/*.sql`.
