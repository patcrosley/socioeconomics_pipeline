# Setup guide

This guide rebuilds the whole project from scratch: the AWS bucket and IAM roles, the Snowflake environment, the dbt project, the extractors, the loader, Airflow and the dashboard. Follow the steps in order: AWS and Snowflake depend on each other, so the setup goes back and forth between them once. Each component also has a README with its commands and layout, and this guide links to it.

All commands are for PowerShell on Windows and are run from the repository root unless a step says otherwise.

## Contents

1. [Prerequisites](#1-prerequisites)
2. [Local environment](#2-local-environment)
3. [Key-pair authentication](#3-key-pair-authentication)
4. [AWS: deploy the bucket and IAM roles](#4-aws-deploy-the-bucket-and-iam-roles)
5. [Snowflake: build the environment](#5-snowflake-build-the-environment)
6. [Link Snowflake and AWS](#6-link-snowflake-and-aws)
7. [dbt](#7-dbt)
8. [Extract the data](#8-extract-the-data)
9. [Load the data into Snowflake](#9-load-the-data-into-snowflake)
10. [Airflow](#10-airflow)
11. [Dashboard](#11-dashboard)
12. [Troubleshooting](#12-troubleshooting)

---

## 1. Prerequisites

| Tool / account | Notes |
| --- | --- |
| Python 3.11+ | Used for `apply.py`, the extractors, the loader, dbt and the dashboard |
| Git | |
| [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) | Configured (`aws configure`) for an identity that can create S3 buckets, IAM roles and CloudFormation stacks |
| OpenSSL | For generating key pairs. It ships with Git for Windows (`C:\Program Files\Git\usr\bin\openssl.exe`) |
| Snowflake account | A user with the `ACCOUNTADMIN`, `SECURITYADMIN` and `SYSADMIN` roles |
| Docker Desktop (with WSL2) and the Astro CLI | To run Airflow in [step 10](#10-airflow) |

The project uses the AWS region `ap-southeast-1`. To use a different one, change it in `infra/aws/s3_and_iam_deploy.ps1` and `.cfnlintrc`.

## 2. Local environment

```powershell
git clone https://github.com/patcrosley/socioeconomics_pipeline.git
cd socioeconomics_pipeline

python -m venv .venv
.venv\Scripts\Activate.ps1

pip install pre-commit dbt==2.0.14 -r snowflake/requirements.txt
pre-commit install
```

The dbt version is the one the Airflow image installs, so local and orchestrated builds behave the same. `pre-commit install` adds a Git hook that runs these linters on every commit:

| Hook | Checks | Config |
| --- | --- | --- |
| sqlfluff | SQL in `snowflake/` and `dbt/` (Snowflake dialect, Jinja templater) | `.sqlfluff` |
| cfn-lint | CloudFormation templates in `infra/aws/` | `.cfnlintrc` |
| ruff | Python lint and format | `pyproject.toml` |

To check the whole repository at once:

```powershell
pre-commit run --all-files
```

## 3. Key-pair authentication

Every Snowflake connection in the project uses key-pair authentication instead of passwords. You need a key pair for:

- **your admin user**, which runs the setup scripts (`apply.py`)
- **each service user** created by the setup scripts: `svc_airflow` (loading), `svc_dbt` (dbt) and `svc_dashboard` (not used in release 1.0, because the dashboard reads CSV files)

Generate a key pair (repeat with a different file name for each user):

```powershell
mkdir $HOME\.ssh\snowflake -Force
cd $HOME\.ssh\snowflake

# Encrypted private key; you will be asked for a passphrase
openssl genrsa 2048 | openssl pkcs8 -topk8 -v2 des3 -inform PEM -out rsa_key.p8

# Matching public key
openssl rsa -in rsa_key.p8 -pubout -out rsa_key.pub
```

For an unencrypted key, replace `-v2 des3` with `-nocrypt` and leave the passphrase variables in `.env` empty.

Assign the public key to your admin user in a Snowflake worksheet. Paste the contents of `rsa_key.pub` without the `-----BEGIN/END PUBLIC KEY-----` lines and without line breaks:

```sql
USE ROLE securityadmin;
ALTER USER <your_admin_user> SET RSA_PUBLIC_KEY = 'MIIBIjANBgkq...';
```

Private keys (`*.p8`) and `.pem` files are listed in `.gitignore`. Keep them outside the repository anyway.

For Airflow ([step 10](#10-airflow)), store the private key of `svc_airflow` alone in `%USERPROFILE%\.snowflake\airflow` and the private key of `svc_dbt` alone in `%USERPROFILE%\.snowflake\dbt`. Each folder holds one key, so a container can only see the key it needs.

## 4. AWS: deploy the bucket and IAM roles

The CloudFormation stack in `infra/aws/s3_and_iam.yaml` creates:

| Resource | Purpose |
| --- | --- |
| `DataBucket` | Raw landing bucket `socio-<env>-raw-<aws_account_id>-<region>`: versioned, encrypted, no public access. Old object versions expire after 30 days. The bucket is kept if the stack is deleted (`DeletionPolicy: Retain`) |
| `SnowflakeReadRole` | IAM role that Snowflake assumes to read the bucket. It can only be assumed by Snowflake's IAM user, with the matching external ID |
| `ExtractorWritePolicy` | Managed policy that allows writing only to the `worldbank/` and `unhcr/` prefixes. Attach it to whatever identity runs the extractors |

The role's trust policy needs Snowflake's IAM user ARN and external ID, which you only get after creating the storage integration in step 5. For the first deployment the template's default values are used as placeholders, and the real values are filled in during [step 6](#6-link-snowflake-and-aws).

Deploy the stack:

```powershell
.\infra\aws\s3_and_iam_deploy.ps1
```

This deploys the stack `socio-dev-data` with `Environment=dev`. Then read the stack outputs:

```powershell
aws cloudformation describe-stacks `
  --stack-name socio-dev-data `
  --region ap-southeast-1 `
  --query "Stacks[0].Outputs" `
  --output table
```

| Output | Where it goes |
| --- | --- |
| `BucketName` | `RAW_BUCKET` in `snowflake/.env`, and the S3 URLs in `04_storage_integration.sql` and `05_stages_and_file_formats.sql` |
| `SnowflakeReadRoleArn` | `STORAGE_AWS_ROLE_ARN` in `04_storage_integration.sql` |
| `ExtractorWritePolicyArn` | Attach to the extractors' IAM user or role |

> The dev and prod Snowflake databases both read from this one bucket. There is no separate prod stack.

### 4.1 Credentials for the extractors

The extractors run as an IAM user that can only write to the bucket. In the AWS console (or with the CLI), create a user such as `socio-extractor`, attach the stack's `ExtractorWritePolicy` (the ARN is the `ExtractorWritePolicyArn` output) and create an access key for it. Save the key in a named profile:

```powershell
aws configure --profile socio-extractor
```

The key then lives only in `~/.aws/credentials`, outside the repository. Airflow reads the same profile ([step 10](#10-airflow)).

## 5. Snowflake: build the environment

The setup is a set of numbered SQL scripts in `snowflake/`. `apply.py` renders them with Jinja and runs them in order against either `dev` or `prod`.

### 5.1 Configure

```powershell
cd snowflake
copy .env.example .env
```

Fill in `.env`:

| Variable | Value |
| --- | --- |
| `SNOWFLAKE_ACCOUNT` | Account identifier, `<orgname>-<accountname>` |
| `SNOWFLAKE_USER` | Your admin user |
| `SNOWFLAKE_PRIVATE_KEY_PATH` | Path to the admin user's `rsa_key.p8` |
| `SNOWFLAKE_PRIVATE_KEY_PASSPHRASE` | Its passphrase, or empty |
| `RAW_BUCKET` | `BucketName` from the stack outputs |

Before the first run, check the values that are still hardcoded in the scripts:

| Script | Value | Set to |
| --- | --- | --- |
| `02_roles_and_users.sql` | `RSA_PUBLIC_KEY` of `svc_airflow`, `svc_dbt` and `svc_dashboard` | The public key of each service user from [step 3](#3-key-pair-authentication) |
| `02_roles_and_users.sql` | `GRANT ROLE ... TO USER admin` | Your admin user's name |
| `04_storage_integration.sql` | `STORAGE_AWS_ROLE_ARN` and `STORAGE_ALLOWED_LOCATIONS` | `SnowflakeReadRoleArn` and your bucket name |
| `05_stages_and_file_formats.sql` | Stage `URL`s | Your bucket name |

### 5.2 Run

```powershell
python apply.py dev                      # all scripts, in order
python apply.py dev 05_stages_and_file_formats.sql 06_raw_tables.sql   # selected scripts only
python apply.py prod                     # production database
```

The scripts are idempotent (`CREATE ... IF NOT EXISTS`, `CREATE OR REPLACE` for stages and file formats), so they can be re-run at any time. Account-level objects (warehouse, roles, users, storage integration) are shared by both environments; running `prod` after `dev` only adds the prod database and its objects.

### 5.3 What the scripts create

| Script | Runs as | Creates |
| --- | --- | --- |
| `01_warehouse_and_monitor.sql` | `ACCOUNTADMIN`, `SYSADMIN` | Resource monitor `socio_monitor` (10 credits per month: notifies at 50% and 80%, suspends at 100%, suspends immediately at 110%) and warehouse `socio_wh` (XS, 60 s auto-suspend) |
| `02_roles_and_users.sql` | `SECURITYADMIN` | Roles `socio_loader`, `socio_transformer`, `socio_reporter` and service users `svc_airflow`, `svc_dbt`, `svc_dashboard` |
| `03_databases_schemas.sql` | `SYSADMIN` | Database `socio_<env>` (transient for dev) with schemas `raw`, `staging`, `intermediate`, `marts` |
| `04_storage_integration.sql` | `ACCOUNTADMIN` | Storage integration `socio_sf_s3` |
| `05_stages_and_file_formats.sql` | `SYSADMIN` | JSON file format and external stages `s3_worldbank_stage`, `s3_unhcr_stage` in `raw` |
| `06_raw_tables.sql` | `SYSADMIN` | Six raw tables: World Bank (indicator values, countries, income levels, indicator definitions) and UNHCR (population, countries) |
| `07_grants.sql` | `SYSADMIN` | Warehouse, database, schema and table grants for the three roles |

Roles and their access:

| Role | Used by | Access |
| --- | --- | --- |
| `socio_loader` | `svc_airflow` (orchestrated loads), your admin user (manual loads) | Insert into and select from `raw` |
| `socio_transformer` | `svc_dbt`, `svc_airflow` | Read `raw`; create tables and views in `staging`, `intermediate`, `marts` |
| `socio_reporter` | `svc_dashboard` | Read `marts`. Not used in release 1.0 |

### 5.4 Service user keys

`02_roles_and_users.sql` sets the public key of all three service users when it creates them ([step 5.1](#51-configure)). The users are created with `IF NOT EXISTS`, so editing a key in the script later does not change a user that already exists. To replace a key, set it directly and update the script to match:

```sql
USE ROLE securityadmin;
ALTER USER svc_dbt SET RSA_PUBLIC_KEY = 'MIIBIjANBgkq...';
```

## 6. Link Snowflake and AWS

The storage integration created in step 5 has its own AWS IAM user and external ID. The IAM role from step 4 must trust exactly those values.

1. In a Snowflake worksheet:

   ```sql
   USE ROLE accountadmin;
   DESC INTEGRATION socio_sf_s3;
   ```

   Copy `STORAGE_AWS_IAM_USER_ARN` and `STORAGE_AWS_EXTERNAL_ID`.

2. Put them in the stack's `SnowflakeIamUserArn` and `SnowflakeExternalId` parameters (their defaults in `s3_and_iam.yaml`), then redeploy:

   ```powershell
   .\infra\aws\s3_and_iam_deploy.ps1
   ```

3. Check that Snowflake can read the bucket:

   ```sql
   USE ROLE sysadmin;
   LIST @socio_dev.raw.s3_worldbank_stage;
   LIST @socio_dev.raw.s3_unhcr_stage;
   ```

   An empty result is fine before any data has been extracted. An access error means the trust policy doesn't match; see [Troubleshooting](#12-troubleshooting).

The IAM user and external ID stay the same as long as the integration exists. If you drop and re-create `socio_sf_s3` (`CREATE OR REPLACE`), repeat this step.

## 7. dbt

The dbt project lives in `dbt/`. Its profile is called `socioeconomic` and is defined in `dbt/profiles.yml`, which reads everything from environment variables, so it holds no credentials and is committed.

### 7.1 Configure

```powershell
cd dbt
copy .env.example .env
```

| Variable | Value |
| --- | --- |
| `SNOWFLAKE_ACCOUNT` | Account identifier, `<orgname>-<accountname>` |
| `DBT_USER` | `svc_dbt`, or your own user |
| `DBT_PRIVATE_KEY_PATH` | Path to that user's `rsa_key.p8` |
| `DBT_PRIVATE_KEY_PASSPHRASE` | Its passphrase, or empty |
| `DBT_SCHEMA` | Your dev schema, e.g. `dbt_<yourname>` (defaults to `dbt_dev`) |

The `dev` target builds into your own schema in `socio_dev` and reads the production raw tables, so the raw layer exists only once. The `prod` target builds into `socio_prod` and is meant to be run by Airflow.

### 7.2 Run

`load_env.ps1` loads `dbt/.env` into the current PowerShell session, so run it again in every new terminal:

```powershell
.\load_env.ps1
dbt deps      # installs dbt_utils
dbt debug     # checks the profile and the connection
```

The first build needs the data from [steps 8 and 9](#8-extract-the-data). Then:

```powershell
dbt seed --target dev
dbt build --target dev
```

Models are organised in layers. `dbt_project.yml` sets their materialisation and schema:

| Folder | Materialised as | Schema in prod |
| --- | --- | --- |
| `models/staging` | view | `staging` |
| `models/intermediate` | table | `intermediate` |
| `models/marts` | table | `marts` |

Seeds go to the `staging` schema. The commands and the layout are described in [`dbt/README.md`](../dbt/README.md), and the design in [`transformation.md`](transformation.md).

## 8. Extract the data

The extractors call the World Bank and UNHCR APIs and write gzipped JSON to the raw bucket. From the repository root, inside the virtual environment:

```powershell
pip install -e "extractors[dev]"
copy .env.example .env      # set RAW_BUCKET to the BucketName output
$env:AWS_PROFILE = "socio-extractor"
socio-extract
socio-extract-unhcr
```

Each command prints a summary line and exits with `1` if anything failed. The install has to be editable, because the extractors find `config/` relative to their source folder. See [`extractors/README.md`](../extractors/README.md) for the options.

## 9. Load the data into Snowflake

The raw tables of the production database receive the new files with `COPY INTO`. Build the production environment first (`python apply.py prod` in [step 5](#52-run)), then, from the repository root:

```powershell
python snowflake/load/copy_raw.py
```

A manual load runs as your admin user. The script reads the `SNOWFLAKE_*` variables from `snowflake/.env` (the same file `apply.py` uses in [step 5.1](#51-configure)), switches to the `socio_loader` role and prints how many files each table loaded. Your admin user holds `socio_loader` through the `GRANT ROLE ... TO USER` lines in `02_roles_and_users.sql`. Variables already set in the session take precedence over the file.

Running it again loads 0 files, because Snowflake skips files it has already loaded.

When Airflow runs the load ([step 10](#10-airflow)), the same script runs as `svc_airflow`. `snowflake/.env` is not mounted into the containers, so the connection comes from `airflow/.env` instead.

## 10. Airflow

Airflow runs the whole chain (extract, load, dbt build) with four DAGs, started by the Astro CLI in Docker. Run from `airflow/`:

1. Put the credentials in your home folder, outside the repository: the `socio-extractor` profile in `%USERPROFILE%\.aws` ([step 4.1](#41-credentials-for-the-extractors)), and the two key folders from [step 3](#3-key-pair-authentication).
2. Create the settings file and fill in your values. It is never committed:

   ```powershell
   cd airflow
   copy .env.example .env
   ```

3. Start Airflow, which builds the image on the first run:

   ```powershell
   astro dev start
   ```

4. Open http://localhost:8080, unpause the four DAGs and trigger `ingest_worldbank` and `ingest_unhcr`. The load and the dbt build start by themselves when their input data has been updated.

The DAGs, the schedule and the design decisions are in [`orchestration.md`](orchestration.md), and the commands and mounts in [`airflow/`](../airflow).

## 11. Dashboard

The dashboard reads two CSV files in `dashboard/data/`, so it needs no Snowflake connection:

```powershell
pip install -r dashboard/requirements.txt
streamlit run dashboard/app.py
```

To refresh the data, download the two marts as CSV from Snowflake with the queries in [`dashboard/`](../dashboard). The design is described in [`dashboard.md`](dashboard.md).
