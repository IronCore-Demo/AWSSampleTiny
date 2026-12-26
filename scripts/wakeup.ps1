<#
.SYNOPSIS
    Wakes ForceGuard Tiny from SLEEP mode (~60-90 sec) and waits for SSM Online.
.DESCRIPTION
    Starts the us-east-1 t3.micro EC2 host, waits for EC2 'running' state, and polls
    AWS Systems Manager until the host registers PingStatus=Online for ForceGuard.
#>

[CmdletBinding()]
param (
    [ValidateSet("dev", "stage", "prod")]
    [string]$Environment = "dev",

    [switch]$SkipSsmWait,
    [string]$AwsProfile = "",
    [string]$PrimaryRegion = "us-east-1"
)

$ErrorActionPreference = "Stop"
$StartTime = Get-Date
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$TfDir = Join-Path $ProjectRoot "terraform\environments\$Environment"

if ($AwsProfile) { $env:AWS_PROFILE = $AwsProfile }

Write-Host "================================================================================" -ForegroundColor Cyan
Write-Host " ForceGuard Tiny - WAKEUP Mode (Resume EC2 Host & Verify SSM)" -ForegroundColor Cyan
Write-Host " Estimated Time: ~60-90 seconds | Active Cost: ~`$0.015/hr (~`$14.22/mo 24/7)" -ForegroundColor Cyan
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
        --filters "Name=tag:Project,Values=forceguard-tiny" "Name=tag:Environment,Values=$Environment" "Name=instance-state-name,Values=stopped,stopping,pending,running" `
        --query "Reservations[0].Instances[0].InstanceId" --output text
}

if (-not $InstanceId -or $InstanceId -eq "None") {
    throw "No forceguard-tiny EC2 instance found in $PrimaryRegion for environment '$Environment'."
}

$CurrentState = aws ec2 describe-instances --instance-ids $InstanceId --region $PrimaryRegion `
    --query "Reservations[0].Instances[0].State.Name" --output text

if ($CurrentState -eq "running") {
    Write-Host "  EC2 host $InstanceId is already running." -ForegroundColor Green
} else {
    Write-Host "  Starting EC2 host $InstanceId in $PrimaryRegion (current state: $CurrentState)..." -ForegroundColor Yellow
    aws ec2 start-instances --instance-ids $InstanceId --region $PrimaryRegion | Out-Null
    Write-Host "  Waiting for instance to reach 'running' state..." -ForegroundColor Yellow
    aws ec2 wait instance-running --instance-ids $InstanceId --region $PrimaryRegion
}

$InstInfo = aws ec2 describe-instances --instance-ids $InstanceId --region $PrimaryRegion `
    --query "Reservations[0].Instances[0].{PrivateIp:PrivateIpAddress,PublicIp:PublicIpAddress}" --output json | ConvertFrom-Json

$SsmStatus = "Unknown"
if (-not $SkipSsmWait) {
    Write-Host "  Waiting for AWS SSM Agent to report Online (up to 90s)..." -ForegroundColor Yellow
    for ($i = 1; $i -le 18; $i++) {
        $SsmStatus = aws ssm describe-instance-information --region $PrimaryRegion `
            --filters "Key=InstanceIds,Values=$InstanceId" `
            --query "InstanceInformationList[0].PingStatus" --output text 2>$null
        if ($SsmStatus -eq "Online") {
            Write-Host "  SSM Agent is Online!" -ForegroundColor Green
            break
        }
        Start-Sleep -Seconds 5
    }
}

$Elapsed = [math]::Round(((Get-Date) - $StartTime).TotalSeconds, 1)
Write-Host "`n================================================================================" -ForegroundColor Green
Write-Host " WAKEUP COMPLETE in ${Elapsed}s" -ForegroundColor Green
Write-Host "================================================================================" -ForegroundColor Green
Write-Host " EC2 Instance ID : $InstanceId ($PrimaryRegion)"
Write-Host " Private IP      : $($InstInfo.PrivateIp)"
Write-Host " Public IP       : $($InstInfo.PublicIp)"
Write-Host " SSM Status      : $SsmStatus"
Write-Host " Ready for ForceGuard scan & PQC upgrade! Run '.\sleep.ps1' when done."
Write-Host "================================================================================" -ForegroundColor Green
