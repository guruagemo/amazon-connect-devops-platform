<#
.SYNOPSIS
  Creates and hardens the S3 bucket that stores Terraform remote state for one environment.

.DESCRIPTION
  One-time bootstrap step per AWS account: Terraform cannot create the bucket
  that holds its own state. Safe to re-run - settings are simply re-applied.

  Applies: versioning, SSE-S3 encryption, public access block,
  HTTPS-only bucket policy, noncurrent-version lifecycle rule, and tags.

.EXAMPLE
  .\scripts\bootstrap-state-bucket.ps1 -EnvName dev -WriteBackendFile
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('dev', 'test', 'prod')]
    [string]$EnvName,

    [string]$Region = 'us-east-1',

    [string]$Prefix = 'jbeid-connect',

    [ValidateRange(1, 3650)]
    [int]$NoncurrentDays = 90,

    [switch]$WriteBackendFile
)

function Assert-Success([string]$Step) {
    if ($LASTEXITCODE -ne 0) {
        throw "Step failed: $Step (AWS CLI exit code $LASTEXITCODE)"
    }
    Write-Host "  [OK] $Step" -ForegroundColor Green
}

function Write-Utf8File([string]$Path, [string]$Content) {
    # UTF-8 without a byte-order mark, so the AWS CLI and Terraform can read it
    [System.IO.File]::WriteAllText($Path, $Content, (New-Object System.Text.UTF8Encoding $false))
}

# ---------------------------------------------------------------------------
# 1. Confirm exactly which account is about to be changed
# ---------------------------------------------------------------------------
$identityJson = aws sts get-caller-identity --output json
Assert-Success 'Read caller identity'
$identity  = $identityJson | ConvertFrom-Json
$AccountId = $identity.Account
$Bucket    = "$Prefix-$EnvName-tfstate-$AccountId"

Write-Host ""
Write-Host "Environment : $EnvName"
Write-Host "Account     : $AccountId"
Write-Host "Identity    : $($identity.Arn)"
Write-Host "Region      : $Region"
Write-Host "Bucket      : $Bucket"
Write-Host ""
$answer = Read-Host "Create/harden this bucket in this account? Type 'yes' to continue"
if ($answer -ne 'yes') {
    Write-Host "Cancelled. Nothing was changed."
    return
}

$work = Join-Path $env:TEMP "tfstate-bootstrap-$EnvName"
New-Item -ItemType Directory -Force -Path $work | Out-Null

# ---------------------------------------------------------------------------
# 2. Create the bucket (skipped if it already exists in this account)
# ---------------------------------------------------------------------------
aws s3api head-bucket --bucket $Bucket 2>$null
if ($LASTEXITCODE -eq 0) {
    Write-Host "  [OK] Bucket already exists - re-applying settings" -ForegroundColor Yellow
}
else {
    if ($Region -eq 'us-east-1') {
        aws s3api create-bucket --bucket $Bucket --region $Region | Out-Null
    }
    else {
        aws s3api create-bucket --bucket $Bucket --region $Region `
            --create-bucket-configuration "LocationConstraint=$Region" | Out-Null
    }
    Assert-Success 'Create bucket'
}

# ---------------------------------------------------------------------------
# 3. Versioning - every state write is kept and recoverable
# ---------------------------------------------------------------------------
aws s3api put-bucket-versioning --bucket $Bucket --versioning-configuration Status=Enabled
Assert-Success 'Enable versioning'

# ---------------------------------------------------------------------------
# 4. Encryption at rest (SSE-S3)
# ---------------------------------------------------------------------------
$encFile = Join-Path $work 'encryption.json'
Write-Utf8File $encFile '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"},"BucketKeyEnabled":true}]}'
aws s3api put-bucket-encryption --bucket $Bucket --server-side-encryption-configuration "file://$encFile"
Assert-Success 'Enforce encryption at rest'

# ---------------------------------------------------------------------------
# 5. Block every form of public access
# ---------------------------------------------------------------------------
aws s3api put-public-access-block --bucket $Bucket `
    --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
Assert-Success 'Block public access'

# ---------------------------------------------------------------------------
# 6. Deny any request that is not HTTPS (encryption in transit)
# ---------------------------------------------------------------------------
$policyFile = Join-Path $work 'policy.json'
$policy = @"
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "DenyInsecureTransport",
      "Effect": "Deny",
      "Principal": "*",
      "Action": "s3:*",
      "Resource": [
        "arn:aws:s3:::$Bucket",
        "arn:aws:s3:::$Bucket/*"
      ],
      "Condition": { "Bool": { "aws:SecureTransport": "false" } }
    }
  ]
}
"@
Write-Utf8File $policyFile $policy
aws s3api put-bucket-policy --bucket $Bucket --policy "file://$policyFile"
Assert-Success 'Require HTTPS (bucket policy)'

# ---------------------------------------------------------------------------
# 7. Lifecycle - expire old state versions, clean up failed uploads
# ---------------------------------------------------------------------------
$lifecycleFile = Join-Path $work 'lifecycle.json'
$lifecycle = @"
{
  "Rules": [
    {
      "ID": "expire-noncurrent-state-versions",
      "Status": "Enabled",
      "Filter": { "Prefix": "" },
      "NoncurrentVersionExpiration": { "NoncurrentDays": $NoncurrentDays },
      "AbortIncompleteMultipartUpload": { "DaysAfterInitiation": 7 }
    }
  ]
}
"@
Write-Utf8File $lifecycleFile $lifecycle
aws s3api put-bucket-lifecycle-configuration --bucket $Bucket --lifecycle-configuration "file://$lifecycleFile"
Assert-Success "Lifecycle rule (noncurrent versions expire after $NoncurrentDays days)"

# ---------------------------------------------------------------------------
# 8. Tags - match the tags Terraform applies to the rest of the project
# ---------------------------------------------------------------------------
aws s3api put-bucket-tagging --bucket $Bucket --tagging `
    "TagSet=[{Key=Application,Value=amazon-connect-devops-platform},{Key=Environment,Value=$EnvName},{Key=Purpose,Value=terraform-state},{Key=ManagedBy,Value=bootstrap-script}]"
Assert-Success 'Apply tags'

# ---------------------------------------------------------------------------
# 9. Verify the settings actually took effect
# ---------------------------------------------------------------------------
$versioning = (aws s3api get-bucket-versioning --bucket $Bucket --output json | ConvertFrom-Json).Status
$algorithm  = (aws s3api get-bucket-encryption --bucket $Bucket --output json | ConvertFrom-Json).ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm
$pab        = (aws s3api get-public-access-block --bucket $Bucket --output json | ConvertFrom-Json).PublicAccessBlockConfiguration
$policyText = aws s3api get-bucket-policy --bucket $Bucket --query Policy --output text

$checks = @(
    [PSCustomObject]@{ Setting = 'Versioning';          Value = $versioning; Pass = ($versioning -eq 'Enabled') }
    [PSCustomObject]@{ Setting = 'Encryption';          Value = $algorithm;  Pass = ($algorithm -eq 'AES256') }
    [PSCustomObject]@{ Setting = 'Public access block'; Value = 'all four';  Pass = ($pab.BlockPublicAcls -and $pab.IgnorePublicAcls -and $pab.BlockPublicPolicy -and $pab.RestrictPublicBuckets) }
    [PSCustomObject]@{ Setting = 'HTTPS-only policy';   Value = 'DenyInsecureTransport'; Pass = ($policyText -match 'DenyInsecureTransport') }
)
Write-Host ""
$checks | Format-Table -AutoSize

if ($checks.Pass -contains $false) {
    throw "Verification failed - review the table above."
}

# ---------------------------------------------------------------------------
# 10. Optional: write terraform/backend-<env>.hcl for local Terraform runs
# ---------------------------------------------------------------------------
if ($WriteBackendFile) {
    $backendPath = Join-Path $PSScriptRoot "..\terraform\backend-$EnvName.hcl"
    $backend = @"
bucket       = "$Bucket"
key          = "amazon-connect/$EnvName/terraform.tfstate"
region       = "$Region"
encrypt      = true
use_lockfile = true
"@
    Write-Utf8File $backendPath ($backend + "`n")
    Write-Host "  [OK] Wrote $backendPath (ignored by Git)" -ForegroundColor Green
}

Remove-Item -Recurse -Force $work

Write-Host ""
Write-Host "Done. Save this value for the '$EnvName' GitHub Environment (Part 6):" -ForegroundColor Cyan
Write-Host "  TF_STATE_BUCKET=$Bucket" -ForegroundColor Cyan