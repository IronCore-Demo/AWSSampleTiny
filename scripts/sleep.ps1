<#
.SYNOPSIS
    Puts ForceGuard Tiny into SLEEP mode (~30-60 sec) to drop cost to ~$2.98/mo.
.DESCRIPTION
    Stops the us-east-1 t3.micro EC2 host so EC2 compute ($7.59/mo) and auto-assigned
    Public IPv4 ($3.65/mo) stop billing immediately. S3, Lambda, CloudFront, API Gateway,
    and EventBridge/SQS remain online at $0.00/mo idle.
#>

[CmdletBinding()]
param (
    [ValidateSet("dev", "stage", "prod")]
    [string]$Environment = "dev",

    [string]$AwsProfile = "",
    [string]$PrimaryRegion = "us-east-1"
)

$ErrorActionPreference = "Stop"
$StartTime = Get-Date
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$TfDir = Join-Path $ProjectRoot "terraform\environments\$Environment"

if ($AwsProfile) { $env:AWS_PROFILE = $AwsProfile }

Write-Host "================================================================================" -ForegroundColor Cyan
Write-Host " ForceGuard Tiny - SLEEP Mode (Pause EC2 & Public IPv4 Billing)" -ForegroundColor Cyan
Write-Host " Estimated Time: ~30-60 seconds | Standing Cost While Sleeping: ~`$2.98/mo" -ForegroundColor Cyan
Write-Host "================================================================================" -ForegroundColor Cyan

$InstanceId = ""
if (Test-Path (Join-Path $TfDir "terraform.tfstate")) {
    Push-Location $TfDir
    try {
        $InstanceId = (terraform output -raw ec2_instance_id 2>$null)
    } finally {
        Pop-Location
    }
}

if (-not $InstanceId) {
    $InstanceId = aws ec2 describe-instances --region $PrimaryRegion `
        --filters "Name=tag:Project,Values=forceguard-tiny" "Name=tag:Environment,Values=$Environment" "Name=instance-state-name,Values=running,pending,stopping,stopped" `
        --query "Reservations[0].Instances[0].InstanceId" --output text
}

if (-not $InstanceId -or $InstanceId -eq "None") {
    throw "No forceguard-tiny EC2 instance found in $PrimaryRegion for environment '$Environment'."
}

$CurrentState = aws ec2 describe-instances --instance-ids $InstanceId --region $PrimaryRegion `
    --query "Reservations[0].Instances[0].State.Name" --output text

if ($CurrentState -eq "stopped") {
    Write-Host "  EC2 host $InstanceId is already stopped (sleeping)." -ForegroundColor Green
} else {
    Write-Host "  Stopping EC2 host $InstanceId in $PrimaryRegion (current state: $CurrentState)..." -ForegroundColor Yellow
    aws ec2 stop-instances --instance-ids $InstanceId --region $PrimaryRegion | Out-Null
    Write-Host "  Waiting for instance to reach 'stopped' state..." -ForegroundColor Yellow
    aws ec2 wait instance-stopped --instance-ids $InstanceId --region $PrimaryRegion
}

$Elapsed = [math]::Round(((Get-Date) - $StartTime).TotalSeconds, 1)
Write-Host "`n================================================================================" -ForegroundColor Green
Write-Host " SLEEP MODE ACTIVE in ${Elapsed}s" -ForegroundColor Green
Write-Host "================================================================================" -ForegroundColor Green
Write-Host " EC2 Host ($InstanceId): STOPPED (`$0.00/hr compute, `$0.00/hr public IPv4)"
Write-Host " Serverless Tier (S3, Lambda, CloudFront, EventBridge, SQS): STILL ONLINE (`$0/mo)"
Write-Host " Standing Cost: ~`$2.98/month (12 GB EBS + 2 KMS keys)"
Write-Host " Run '.\wakeup.ps1' (~60-90s) whenever you are ready to demo ForceGuard again."
Write-Host "================================================================================" -ForegroundColor Green
