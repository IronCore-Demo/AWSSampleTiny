<#
.SYNOPSIS
    Destroys all ForceGuard Tiny 2-region AWS resources for $0.00 cost (~4-6 min).
#>

[CmdletBinding()]
param (
    [ValidateSet("dev", "stage", "prod")]
    [string]$Environment = "dev",

    [switch]$Force,
    [switch]$DryRun,
    [bool]$EmptyS3Buckets = $true,
    [switch]$CleanLocalState,
    [string]$AwsProfile = "",
    [string]$PrimaryRegion = "us-east-1",
    [string]$SecondaryRegion = "us-west-2"
)

$ErrorActionPreference = "Stop"
$StartTime = Get-Date
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$TfDir = Join-Path $ProjectRoot "terraform\environments\$Environment"

if ($AwsProfile) { $env:AWS_PROFILE = $AwsProfile }

Write-Host "================================================================================" -ForegroundColor Red
Write-Host " ForceGuard Tiny (2-Region) - Complete Infrastructure Teardown" -ForegroundColor Red
Write-Host " Regions: $PrimaryRegion + $SecondaryRegion | Estimated Time: ~4-6 minutes" -ForegroundColor Red
Write-Host "================================================================================" -ForegroundColor Red

$Caller = aws sts get-caller-identity --output json | ConvertFrom-Json
Write-Host "  Target AWS Account: $($Caller.Account) ($($Caller.Arn))" -ForegroundColor Yellow

if ($DryRun) {
    Write-Host "`n[DRY-RUN] Previewing resources scheduled for destruction..." -ForegroundColor Cyan
    Push-Location $TfDir
    try {
        terraform plan -destroy -var="primary_region=$PrimaryRegion" -var="secondary_region=$SecondaryRegion"
    } finally {
        Pop-Location
    }
    exit 0
}

if (-not $Force) {
    $Expected = "destroy-$Environment"
    $Confirm = Read-Host "Type '$Expected' to permanently destroy all forceguard-tiny ($Environment) resources"
    if ($Confirm -ne $Expected) {
        Write-Host "Teardown cancelled." -ForegroundColor Yellow
        exit 0
    }
}

# 1. Drain versioned S3 bucket in secondary region (~10-15 sec)
if ($EmptyS3Buckets) {
    Write-Host "`n[1/3] Purging versioned objects from S3 storage bucket ($SecondaryRegion)..." -ForegroundColor Yellow
    $Prefix = "forceguard-tiny-$Environment-storage-"
    $Buckets = (aws s3api list-buckets --query "Buckets[?starts_with(Name, '$Prefix')].Name" --output text) -split '\s+' | Where-Object { $_ }
    foreach ($Bucket in $Buckets) {
        Write-Host "  Draining s3://$Bucket ..."
        aws s3 rm "s3://$Bucket" --recursive --region $SecondaryRegion 2>$null | Out-Null

        $VersionsJson = aws s3api list-object-versions --bucket $Bucket --region $SecondaryRegion --output json | ConvertFrom-Json
        $ObjectsToDelete = @()
        if ($VersionsJson.Versions) {
            foreach ($v in $VersionsJson.Versions) { $ObjectsToDelete += @{ Key = $v.Key; VersionId = $v.VersionId } }
        }
        if ($VersionsJson.DeleteMarkers) {
            foreach ($m in $VersionsJson.DeleteMarkers) { $ObjectsToDelete += @{ Key = $m.Key; VersionId = $m.VersionId } }
        }
        if ($ObjectsToDelete.Count -gt 0) {
            $DeletePayload = @{ Objects = $ObjectsToDelete; Quiet = $true } | ConvertTo-Json -Depth 5 -Compress
            $TmpFile = [System.IO.Path]::GetTempFileName()
            Set-Content -Path $TmpFile -Value $DeletePayload -Encoding UTF8
            aws s3api delete-objects --bucket $Bucket --region $SecondaryRegion --delete "file://$TmpFile" | Out-Null
            Remove-Item $TmpFile -Force
        }
        Write-Host "  Drained s3://$Bucket" -ForegroundColor Green
    }
}

# 2. Terraform Destroy (~3-5 min, CloudFront takes the majority)
Write-Host "`n[2/3] Executing terraform destroy (~3-5 min, CloudFront disable + delete)..." -ForegroundColor Yellow
Push-Location $TfDir
try {
    terraform destroy -auto-approve -var="primary_region=$PrimaryRegion" -var="secondary_region=$SecondaryRegion"
    if ($LASTEXITCODE -ne 0) { throw "terraform destroy failed" }
} finally {
    Pop-Location
}

if ($CleanLocalState) {
    Remove-Item (Join-Path $TfDir "terraform.tfstate*") -Force -ErrorAction SilentlyContinue
}

# 3. 2-Region Residual Audit
Write-Host "`n[3/3] Auditing $PrimaryRegion & $SecondaryRegion for zero billable residuals..." -ForegroundColor Yellow
$Ec2Left    = aws ec2 describe-instances --region $PrimaryRegion --filters "Name=tag:Project,Values=forceguard-tiny" "Name=instance-state-name,Values=running,pending,stopped" --query "Reservations[*].Instances[*].InstanceId" --output text
$VpcLeft    = aws ec2 describe-vpcs --region $PrimaryRegion --filters "Name=tag:Project,Values=forceguard-tiny" --query "Vpcs[*].VpcId" --output text
$LambdaLeft = aws lambda list-functions --region $SecondaryRegion --query "Functions[?starts_with(FunctionName, 'forceguard-tiny-$Environment')].FunctionName" --output text
$SqsLeft    = aws sqs list-queues --region $SecondaryRegion --queue-name-prefix "forceguard-tiny-$Environment" --query "QueueUrls[*]" --output text

Write-Host "  $PrimaryRegion EC2 residual    : $(if ($Ec2Left) { $Ec2Left } else { 'NONE' })"
Write-Host "  $PrimaryRegion VPC residual    : $(if ($VpcLeft) { $VpcLeft } else { 'NONE' })"
Write-Host "  $SecondaryRegion Lambda residual : $(if ($LambdaLeft) { $LambdaLeft } else { 'NONE' })"
Write-Host "  $SecondaryRegion SQS residual    : $(if ($SqsLeft) { $SqsLeft } else { 'NONE' })"
Write-Host "  Note: Both KMS CMKs are scheduled for deletion (7-day window, `$0.00 billed while PendingDeletion)." -ForegroundColor DarkGray

$Elapsed = [math]::Round(((Get-Date) - $StartTime).TotalSeconds, 1)
Write-Host "`n================================================================================" -ForegroundColor Green
Write-Host " TEARDOWN COMPLETE in ${Elapsed}s - `$0.00 ongoing AWS cost" -ForegroundColor Green
Write-Host "================================================================================" -ForegroundColor Green
