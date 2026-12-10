# Setup guide

This guide rebuilds the project's infrastructure from scratch: the AWS bucket and IAM roles, the Snowflake environment and the dbt project. Follow the steps in order: AWS and Snowflake depend on each other, so the setup goes back and forth between them once.

All commands are for PowerShell on Windows and are run from the repository root unless a step says otherwise.

## Contents

1. [Prerequisites](#1-prerequisites)
2. [Local environment](#2-local-environment)
3. [Key-pair authentication](#3-key-pair-authentication)
4. [AWS: deploy the bucket and IAM roles](#4-aws-deploy-the-bucket-and-iam-roles)
5. [Snowflake: build the environment](#5-snowflake-build-the-environment)
6. [Link Snowflake and AWS](#6-link-snowflake-and-aws)
7. [dbt](#7-dbt)
8. [Troubleshooting](#8-troubleshooting)

---

## 1. Prerequisites

| Tool / account | Notes |
| --- | --- |
| Python 3.11+ | Used for `apply.py`, the extractors and dbt |
| Git | |
| [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) | Configured (`aws configure`) for an identity that can create S3 buckets, IAM roles and CloudFormation stacks |
| OpenSSL | For generating key pairs. It ships with Git for Windows (`C:\Program Files\Git\usr\bin\openssl.exe`) |
| Snowflake account | A user with the `ACCOUNTADMIN`, `SECURITYADMIN` and `SYSADMIN` roles |

The project uses the AWS region `ap-southeast-1`. To use a different one, change it in `infra/aws/s3_and_iam_deploy.ps1` and `.cfnlintrc`.

## 2. Local environment

```powershell
git clone https://github.com/patcrosley/socioeconomics_pipeline.git
cd socioeconomics_pipeline

python -m venv .venv
.venv\Scripts\Activate.ps1

pip install pre-commit dbt-snowflake -r snowflake/requirements.txt
pre-commit install
```

`pre-commit install` adds a Git hook that runs these linters on every commit:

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
- **each service user** created by the setup scripts: `svc_airflow`, `svc_dbt` and `svc_dashboard`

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
| `SVC_*_PUBLIC_KEY` | Public keys of the service users |

Before the first run, check the values that are still hardcoded in the scripts:

| Script | Value | Set to |
| --- | --- | --- |
| `02_roles_and_users.sql` | `RSA_PUBLIC_KEY` of `svc_airflow` | Your `svc_airflow` public key |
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
| `06_raw_tables.sql` | `SYSADMIN` | Raw tables for World Bank (indicator values, countries, indicators) and UNHCR (population, countries) |
| `07_grants.sql` | `SYSADMIN` | Warehouse, database, schema and table grants for the three roles |

Roles and their access:

| Role | Used by | Access |
| --- | --- | --- |
| `socio_loader` | `svc_airflow` | Insert into and select from `raw` |
| `socio_transformer` | `svc_dbt`, `svc_airflow` | Read `raw`; create tables and views in `staging`, `intermediate`, `marts` |
| `socio_reporter` | `svc_dashboard` | Read `marts` |

### 5.4 Service user keys

`svc_dbt` and `svc_dashboard` are created without a public key. Assign their keys once:

```sql
USE ROLE securityadmin;
ALTER USER svc_dbt SET RSA_PUBLIC_KEY = 'MIIBIjANBgkq...';
ALTER USER svc_dashboard SET RSA_PUBLIC_KEY = 'MIIBIjANBgkq...';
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

   An empty result is fine before any data has been extracted. An access error means the trust policy doesn't match; see [Troubleshooting](#8-troubleshooting).

The IAM user and external ID stay the same as long as the integration exists. If you drop and re-create `socio_sf_s3` (`CREATE OR REPLACE`), repeat this step.

## 7. dbt

The dbt project lives in `dbt/`. Its profile is called `socioeconomic` and is kept outside the repository in `~/.dbt/profiles.yml`.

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

### 7.2 Profile

Create `~/.dbt/profiles.yml`:

```yaml
socioeconomic:
  target: dev
  outputs:
    dev:
      type: snowflake
      account: "{{ env_var('SNOWFLAKE_ACCOUNT') }}"
      user: "{{ env_var('DBT_USER') }}"
      private_key_path: "{{ env_var('DBT_PRIVATE_KEY_PATH') }}"
      private_key_passphrase: "{{ env_var('DBT_PRIVATE_KEY_PASSPHRASE', '') }}"
      role: socio_transformer
      warehouse: socio_wh
      database: socio_dev
      schema: "{{ env_var('DBT_SCHEMA', 'dbt_dev') }}"
      threads: 4

    prod:
      type: snowflake
      account: "{{ env_var('SNOWFLAKE_ACCOUNT') }}"
      user: "{{ env_var('DBT_USER') }}"
      private_key_path: "{{ env_var('DBT_PRIVATE_KEY_PATH') }}"
      private_key_passphrase: "{{ env_var('DBT_PRIVATE_KEY_PASSPHRASE', '') }}"
      role: socio_transformer
      warehouse: socio_wh
      database: socio_prod
      schema: staging
      threads: 4
```

### 7.3 Run

`load_env.ps1` loads `dbt/.env` into the current PowerShell session, so run it again in every new terminal:

```powershell
.\load_env.ps1
dbt deps      # installs dbt_utils
dbt debug     # checks the profile and the connection
```

Models are organised in layers. `dbt_project.yml` sets their materialisation and schema:

| Folder | Materialised as | Schema |
| --- | --- | --- |
| `models/staging` | view | `staging` |
| `models/intermediate` | view | `intermediate` |
| `models/marts` | table | `marts` |

## 8. Troubleshooting

| Symptom | Cause and fix |
| --- | --- |
| `apply.py` fails with `KeyError: 'SNOWFLAKE_...'` | A variable is missing from `snowflake/.env` |
| `jinja2.exceptions.UndefinedError` | A script uses a `{{ variable }}` that is neither in `.env` nor supplied by `apply.py` (`db`, `env`) |
| `JWT token is invalid` | The public key assigned to the user doesn't match the private key, or it was pasted with the BEGIN/END lines or line breaks. Compare with `DESC USER <user>` (`RSA_PUBLIC_KEY_FP`) |
| `Insufficient privileges` while running a script | Your admin user lacks one of `ACCOUNTADMIN`, `SECURITYADMIN`, `SYSADMIN` |
| `LIST @stage` returns `Access Denied` or `Error assuming AWS_ROLE` | The IAM role's trust policy doesn't match the integration. Repeat [step 6](#6-link-snowflake-and-aws), and check that the stage URLs are inside `STORAGE_ALLOWED_LOCATIONS` |
| `CloudFormation deploy failed` with `No changes to deploy` | Nothing changed in the template or parameters. This is not an error |
| `dbt debug` cannot find the profile | `~/.dbt/profiles.yml` is missing, or the profile name isn't `socioeconomic` |
| `dbt debug` complains about `env_var` | `load_env.ps1` wasn't run in the current terminal |
| sqlfluff fails on a Jinja variable | Add a lint-only value for it under `[sqlfluff:templater:jinja:context]` in `.sqlfluff` |
