<#
.SYNOPSIS
    Deploys the ForceGuard Tiny 2-Region AWS PQC Demo Stack (~4-6 min).
.DESCRIPTION
    Packages lambda/lambda.zip, provisions Terraform across us-east-1 and us-west-2,
    builds and uploads the React dashboard to S3 (/web/), invalidates CloudFront,
    and runs end-to-end verification.
#>

[CmdletBinding()]
param (
    [ValidateSet("dev", "stage", "prod")]
    [string]$Environment = "dev",

    [switch]$AutoApprove,
    [bool]$BuildFrontend = $true,
    [bool]$Verify = $true,
    [switch]$SkipSmokeTest,
    [string]$AwsProfile = "",
    [string]$PrimaryRegion = "us-east-1",
    [string]$SecondaryRegion = "us-west-2"
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
$StartTime = Get-Date
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$TfDir = Join-Path $ProjectRoot "terraform\environments\$Environment"
$LambdaDir = Join-Path $ProjectRoot "lambda"
$WebDir = Join-Path $ProjectRoot "web"

if ($AwsProfile) { $env:AWS_PROFILE = $AwsProfile }

Write-Host "================================================================================" -ForegroundColor Cyan
Write-Host " ForceGuard Tiny (2-Region) - Automated Deployment" -ForegroundColor Cyan
Write-Host " Regions: $PrimaryRegion (Host/KMS-RSA/CDN) + $SecondaryRegion (S3/EventBridge/Lambda/KMS-AES)" -ForegroundColor Cyan
Write-Host " Estimated Time: ~4-6 minutes | Cost: ~`$14.22/mo (24/7) or ~`$2.98/mo (sleep)" -ForegroundColor Cyan
Write-Host "================================================================================" -ForegroundColor Cyan

# 1. Prerequisites & AWS identity check
Write-Host "`n[1/5] Validating prerequisites & AWS credentials..." -ForegroundColor Yellow
foreach ($tool in @("aws", "terraform", "node", "npm")) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "Missing required tool: $tool"
    }
}
$Caller = aws sts get-caller-identity --output json | ConvertFrom-Json
if (-not $Caller.Account) { throw "AWS authentication failed. Run 'aws configure' first." }
Write-Host "  Authenticated AWS Account: $($Caller.Account) ($($Caller.Arn))" -ForegroundColor Green

# 2. Package Lambda archive (<5 sec)
Write-Host "`n[2/5] Packaging Lambda function (lambda/lambda.zip)..." -ForegroundColor Yellow
$LambdaSrc = Join-Path $LambdaDir "index.mjs"
$LambdaZip = Join-Path $LambdaDir "lambda.zip"
if (-not (Test-Path $LambdaSrc)) { throw "Lambda source not found at $LambdaSrc" }
Compress-Archive -Path $LambdaSrc -DestinationPath $LambdaZip -Force
Write-Host "  Packaged: $LambdaZip" -ForegroundColor Green

# 3. Terraform Init & Apply (~2.5-4 min)
Write-Host "`n[3/5] Provisioning 2-region AWS infrastructure via Terraform (~2.5-4 min)..." -ForegroundColor Yellow
Push-Location $TfDir
try {
    terraform init -upgrade
    if ($LASTEXITCODE -ne 0) { throw "terraform init failed" }

    $ApplyArgs = @(
        "apply",
        "-var=primary_region=$PrimaryRegion",
        "-var=secondary_region=$SecondaryRegion"
    )
    if ($AutoApprove) { $ApplyArgs += "-auto-approve" }

    terraform @ApplyArgs
    if ($LASTEXITCODE -ne 0) { throw "terraform apply failed" }

    $Outputs = terraform output -json | ConvertFrom-Json
} finally {
    Pop-Location
}

$BucketName   = $Outputs.s3_bucket_name.value
$DistId       = $Outputs.cloudfront_distribution_id.value
$CloudFrontUrl = $Outputs.cloudfront_url.value
$Ec2Id        = $Outputs.ec2_instance_id.value
$VpcId        = $Outputs.vpc_id.value
$EventBus     = $Outputs.event_bus_name.value
$KmsSymArn    = $Outputs.kms_keys.value.symmetric_us_west_2_arn
$KmsRsaArn    = $Outputs.kms_keys.value.rsa_2048_us_east_1_arn

# 4. Build & Deploy Web Dashboard (~30-45 sec)
if ($BuildFrontend) {
    Write-Host "`n[4/5] Building and uploading React dashboard to s3://$BucketName/web/ (~30-45 sec)..." -ForegroundColor Yellow
    Push-Location $WebDir
    try {
        if (-not (Test-Path (Join-Path $WebDir "node_modules"))) {
            npm install
            if ($LASTEXITCODE -ne 0) { throw "npm install failed" }
        }
        npm run build
        if ($LASTEXITCODE -ne 0) { throw "npm run build failed" }
    } finally {
        Pop-Location
    }

    aws s3 sync (Join-Path $WebDir "dist") "s3://$BucketName/web/" --region $SecondaryRegion --delete
    if ($LASTEXITCODE -ne 0) { throw "S3 web sync failed" }

    aws cloudfront create-invalidation --distribution-id $DistId --paths "/*" | Out-Null
    Write-Host "  Dashboard deployed & CloudFront invalidation triggered." -ForegroundColor Green
} else {
    Write-Host "`n[4/5] Skipping frontend build (-BuildFrontend `$false)." -ForegroundColor DarkGray
}

# 5. Post-deployment Verification (~15-25 sec)
if ($Verify) {
    Write-Host "`n[5/5] Running post-deployment verification (~15-25 sec)..." -ForegroundColor Yellow
    $VerifyScript = Join-Path $PSScriptRoot "verify.ps1"
    $VerifyParams = @{
        Environment     = $Environment
        PrimaryRegion   = $PrimaryRegion
        SecondaryRegion = $SecondaryRegion
    }
    if ($SkipSmokeTest) { $VerifyParams["SkipSmokeTest"] = $true }
    if ($AwsProfile) { $VerifyParams["AwsProfile"] = $AwsProfile }
    & $VerifyScript @VerifyParams
} else {
    Write-Host "`n[5/5] Skipping verification (-Verify `$false)." -ForegroundColor DarkGray
}

$Elapsed = [math]::Round(((Get-Date) - $StartTime).TotalSeconds, 1)
Write-Host "`n================================================================================" -ForegroundColor Green
Write-Host " DEPLOYMENT COMPLETE in ${Elapsed}s" -ForegroundColor Green
Write-Host "================================================================================" -ForegroundColor Green
Write-Host " Dashboard & API URL : $CloudFrontUrl"
Write-Host " ForceGuard VPC ID   : $VpcId ($PrimaryRegion)"
Write-Host " ForceGuard EC2 ID   : $Ec2Id ($PrimaryRegion, SSM-managed t3.micro)"
Write-Host " Storage S3 Bucket   : $BucketName ($SecondaryRegion)"
Write-Host " Message Bus         : $EventBus ($SecondaryRegion)"
Write-Host " KMS Key #1 (AES256) : $KmsSymArn ($SecondaryRegion)"
Write-Host " KMS Key #2 (RSA2048): $KmsRsaArn ($PrimaryRegion - PQC Upgrade Target)"
Write-Host ""
Write-Host " Next Commands:"
Write-Host "   Pause billing (~`$2.98/mo) : .\sleep.ps1"
Write-Host "   Resume host (~60-90s)     : .\wakeup.ps1"
Write-Host "   Full `$0.00 teardown       : .\teardown.ps1"
Write-Host "================================================================================" -ForegroundColor Green
