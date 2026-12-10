# infra/aws

CloudFormation stack for the project's AWS resources: the raw data bucket and the IAM access that Snowflake and the extractors need.

For first-time setup, including the two-step link with Snowflake, see [docs/setup.md](../../docs/setup.md#4-aws-deploy-the-bucket-and-iam-roles). For the reasoning behind the design, see [docs/architecture.md](../../docs/architecture.md#3-aws).

## Contents

| File | Purpose |
| --- | --- |
| `s3_and_iam.yaml` | CloudFormation template |
| `s3_and_iam_deploy.ps1` | Deploys the template as stack `socio-dev-data` in `ap-southeast-1` |

## Resources

| Logical ID | Type | Purpose |
| --- | --- | --- |
| `DataBucket` | `AWS::S3::Bucket` | Raw landing bucket, `<ProjectName>-<Environment>-raw-<account_id>-<region>` |
| `SnowflakeReadRole` | `AWS::IAM::Role` | Assumed by the Snowflake storage integration to read the bucket |
| `ExtractorWritePolicy` | `AWS::IAM::ManagedPolicy` | Lets the extractors write raw files |

### DataBucket

| Setting | Value |
| --- | --- |
| Versioning | Enabled |
| Encryption | SSE-S3 (AES-256) |
| Public access | Fully blocked |
| Lifecycle | Non-current versions expire after 30 days; incomplete multipart uploads are aborted after 7 days |
| Deletion | `DeletionPolicy` and `UpdateReplacePolicy` are `Retain`: deleting the stack, or a change that replaces the bucket, leaves the bucket and its data in place |

Raw files go under one prefix per source: `worldbank/` and `unhcr/`.

### SnowflakeReadRole

- **Trust:** can only be assumed by Snowflake's IAM user (`SnowflakeIamUserArn`), and only with the integration's external ID (`SnowflakeExternalId`).
- **Permissions:** `s3:GetObject` and `s3:GetObjectVersion` on the bucket's objects; `s3:ListBucket` and `s3:GetBucketLocation` on the bucket.

### ExtractorWritePolicy

- `s3:PutObject` on `worldbank/*` and `unhcr/*` only.
- `s3:ListBucket` on the bucket.

The policy isn't attached to anything by the stack. Attach it to the IAM user or role that runs the extractors, using the `ExtractorWritePolicyArn` output.

## Parameters

| Parameter | Default | Description |
| --- | --- | --- |
| `ProjectName` | `socio` | Lowercase prefix for resource names |
| `Environment` | `dev` | `dev` or `prod` |
| `SnowflakeIamUserArn` | Current account's value | `STORAGE_AWS_IAM_USER_ARN` from `DESC INTEGRATION socio_sf_s3` |
| `SnowflakeExternalId` | Current account's value | `STORAGE_AWS_EXTERNAL_ID` from `DESC INTEGRATION socio_sf_s3` |

The Snowflake defaults belong to the current Snowflake account. In a new account, replace them after creating the storage integration (see [Linking with Snowflake](#linking-with-snowflake)).

## Outputs

| Output | Used for |
| --- | --- |
| `BucketName` | `RAW_BUCKET` in `snowflake/.env`; the S3 URLs in `snowflake/04_storage_integration.sql` and `05_stages_and_file_formats.sql` |
| `SnowflakeReadRoleArn` | `STORAGE_AWS_ROLE_ARN` in `snowflake/04_storage_integration.sql` |
| `ExtractorWritePolicyArn` | Attaching write access to the extractors' identity |

To list them:

```powershell
aws cloudformation describe-stacks `
  --stack-name socio-dev-data `
  --region ap-southeast-1 `
  --query "Stacks[0].Outputs" `
  --output table
```

## Deploying

```powershell
.\infra\aws\s3_and_iam_deploy.ps1
```

The script runs `aws cloudformation deploy` with:

| Option | Value |
| --- | --- |
| Stack name | `socio-dev-data` |
| Region | `ap-southeast-1` |
| Parameters | `Environment=dev`; everything else uses the template defaults |
| Capabilities | `CAPABILITY_IAM`, because the stack creates IAM resources |

It throws if the deploy fails. Your AWS CLI identity needs permission to manage CloudFormation stacks, S3 buckets and IAM roles and policies.

> If nothing changed in the template or parameters, `aws cloudformation deploy` reports "No changes to deploy" with a non-zero exit code, so the script throws. The stack is unaffected.

To override a parameter without editing the template, run the command directly:

```powershell
aws cloudformation deploy `
  --template-file infra/aws/s3_and_iam.yaml `
  --stack-name socio-dev-data `
  --region ap-southeast-1 `
  --capabilities CAPABILITY_IAM `
  --parameter-overrides Environment=dev SnowflakeIamUserArn=<arn> SnowflakeExternalId=<id>
```

## Linking with Snowflake

The role's trust policy and the Snowflake storage integration each need a value from the other, so a fresh setup takes two deployments:

1. Deploy the stack. Use `SnowflakeReadRoleArn` from the outputs in `snowflake/04_storage_integration.sql` and create the integration.
2. In Snowflake, run `DESC INTEGRATION socio_sf_s3` and copy `STORAGE_AWS_IAM_USER_ARN` and `STORAGE_AWS_EXTERNAL_ID`.
3. Redeploy the stack with those values as `SnowflakeIamUserArn` and `SnowflakeExternalId`.
4. Check with `LIST @socio_dev.raw.s3_worldbank_stage;` in Snowflake.

Repeat steps 2–3 whenever the integration is re-created.

## Environments

There is one stack, `socio-dev-data`, and both Snowflake databases (`socio_dev` and `socio_prod`) read from its bucket. The template supports `Environment=prod`, which would create a second, separate bucket and role, but nothing uses one today.

## Linting

cfn-lint checks the template on every commit (configured in the root `.cfnlintrc`). To run it on its own:

```powershell
pre-commit run cfn-lint-rc --files infra/aws/s3_and_iam.yaml
```

## Deleting the stack

```powershell
aws cloudformation delete-stack --stack-name socio-dev-data --region ap-southeast-1
```

This deletes the IAM role and policy but keeps the bucket and its data. Snowflake's stages stop working until the role exists again. A redeployed role gets a new ARN (CloudFormation adds a random suffix to the name), so after redeploying, update `STORAGE_AWS_ROLE_ARN` in `04_storage_integration.sql` and apply it to the existing integration with `ALTER STORAGE INTEGRATION socio_sf_s3 SET STORAGE_AWS_ROLE_ARN = '<new arn>';`. Re-running the script alone won't change it, because it uses `IF NOT EXISTS`. To remove the bucket as well, empty it (including all object versions) and delete it separately.
