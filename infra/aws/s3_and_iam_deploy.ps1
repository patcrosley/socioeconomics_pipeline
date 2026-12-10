$ErrorActionPreference = "Stop"
$template = Join-Path $PSScriptRoot "s3_and_iam.yaml"

aws cloudformation deploy `
  --template-file $template `
  --stack-name socio-dev-data `
  --region ap-southeast-1 `
  --parameter-overrides Environment=dev `
  --capabilities CAPABILITY_IAM `
  
if ($LASTEXITCODE -ne 0) { throw "CloudFormation deploy failed (exit code $LASTEXITCODE)" }
