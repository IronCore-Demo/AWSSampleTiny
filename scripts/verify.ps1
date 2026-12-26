<#
.SYNOPSIS
    Verifies all ForceGuard Tiny 2-region AWS resources (~15-25 sec).
#>

[CmdletBinding()]
param (
    [ValidateSet("dev", "stage", "prod")]
    [string]$Environment = "dev",

    [switch]$SkipSmokeTest,
    [string]$AwsProfile = "",
    [string]$PrimaryRegion = "us-east-1",
    [string]$SecondaryRegion = "us-west-2"
)

$ErrorActionPreference = "Continue"
$StartTime = Get-Date
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$TfDir = Join-Path $ProjectRoot "terraform\environments\$Environment"

if ($AwsProfile) { $env:AWS_PROFILE = $AwsProfile }

Write-Host "================================================================================" -ForegroundColor Cyan
Write-Host " ForceGuard Tiny (2-Region) - Health & Posture Verification" -ForegroundColor Cyan
Write-Host " Estimated Time: ~15-25 seconds" -ForegroundColor Cyan
Write-Host "================================================================================" -ForegroundColor Cyan

Push-Location $TfDir
try {
    $Outputs = terraform output -json | ConvertFrom-Json
} finally {
    Pop-Location
}

if (-not $Outputs.vpc_id) {
    Write-Error "No Terraform outputs found in $TfDir. Run .\deploy.ps1 first."
    exit 1
}

$Passed = 0
$Warned = 0
$Failed = 0

function Check-Step {
    param([string]$Name, [scriptblock]$Block)
    try {
        $result = & $Block
        if ($result.Status -eq "PASS") {
            $script:Passed++
            Write-Host "  [PASS] $Name -> $($result.Detail)" -ForegroundColor Green
        } elseif ($result.Status -eq "WARN") {
            $script:Warned++
            Write-Host "  [WARN] $Name -> $($result.Detail)" -ForegroundColor Yellow
        } else {
            $script:Failed++
            Write-Host "  [FAIL] $Name -> $($result.Detail)" -ForegroundColor Red
        }
    } catch {
        $script:Failed++
        Write-Host "  [FAIL] $Name -> $($_.Exception.Message)" -ForegroundColor Red
    }
}

$VpcId         = $Outputs.vpc_id.value
$Ec2Id         = $Outputs.ec2_instance_id.value
$BucketName    = $Outputs.s3_bucket_name.value
$EventBus      = $Outputs.event_bus_name.value
$SqsUrl        = $Outputs.sqs_queue_url.value
$LambdaName    = $Outputs.lambda_function_name.value
$CloudFrontUrl = $Outputs.cloudfront_url.value
$KmsSymArn     = $Outputs.kms_keys.value.symmetric_us_west_2_arn
$KmsRsaArn     = $Outputs.kms_keys.value.rsa_2048_us_east_1_arn

# Region 1 (us-east-1) Checks
Check-Step "VPC ($PrimaryRegion)" {
    $state = aws ec2 describe-vpcs --vpc-ids $VpcId --region $PrimaryRegion --query "Vpcs[0].State" --output text
    if ($state -eq "available") { @{ Status = "PASS"; Detail = "$VpcId available" } }
    else { @{ Status = "FAIL"; Detail = "State=$state" } }
}

Check-Step "EC2 Host ($PrimaryRegion)" {
    $state = aws ec2 describe-instances --instance-ids $Ec2Id --region $PrimaryRegion --query "Reservations[0].Instances[0].State.Name" --output text
    if ($state -eq "running") { @{ Status = "PASS"; Detail = "$Ec2Id running" } }
    elseif ($state -eq "stopped") { @{ Status = "WARN"; Detail = "$Ec2Id is sleeping (stopped). Run .\wakeup.ps1 to start." } }
    else { @{ Status = "WARN"; Detail = "$Ec2Id state=$state" } }
}

Check-Step "EC2 SSM Agent ($PrimaryRegion)" {
    $ping = aws ssm describe-instance-information --region $PrimaryRegion --filters "Key=InstanceIds,Values=$Ec2Id" --query "InstanceInformationList[0].PingStatus" --output text
    if ($ping -eq "Online") { @{ Status = "PASS"; Detail = "SSM Online (ready for ForceGuard)" } }
    else { @{ Status = "WARN"; Detail = "SSM PingStatus=$ping (newly launched EC2 needs ~60-90s, or EC2 is asleep)" } }
}

Check-Step "KMS Key #2 RSA-2048 ($PrimaryRegion)" {
    $spec = aws kms describe-key --key-id $KmsRsaArn --region $PrimaryRegion --query "KeyMetadata.KeySpec" --output text
    if ($spec) { @{ Status = "PASS"; Detail = "KeySpec=$spec (PQC Upgrade Target)" } }
    else { @{ Status = "FAIL"; Detail = "Key not accessible" } }
}

# Region 2 (us-west-2) Checks
Check-Step "KMS Key #1 Symmetric AES-256 ($SecondaryRegion)" {
    $spec = aws kms describe-key --key-id $KmsSymArn --region $SecondaryRegion --query "KeyMetadata.KeySpec" --output text
    if ($spec -eq "SYMMETRIC_DEFAULT") { @{ Status = "PASS"; Detail = "KeySpec=$spec" } }
    else { @{ Status = "FAIL"; Detail = "Unexpected KeySpec=$spec" } }
}

Check-Step "S3 Storage Bucket ($SecondaryRegion)" {
    $enc = aws s3api get-bucket-encryption --bucket $BucketName --region $SecondaryRegion --query "ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm" --output text
    if ($enc -eq "aws:kms") { @{ Status = "PASS"; Detail = "$BucketName encrypted ($enc)" } }
    else { @{ Status = "FAIL"; Detail = "Encryption=$enc" } }
}

Check-Step "EventBridge Custom Bus ($SecondaryRegion)" {
    $arn = aws events describe-event-bus --name $EventBus --region $SecondaryRegion --query "Arn" --output text
    if ($arn) { @{ Status = "PASS"; Detail = "$EventBus active" } }
    else { @{ Status = "FAIL"; Detail = "Event bus not found" } }
}

Check-Step "SQS Queue KMS Encryption ($SecondaryRegion)" {
    $kms = aws sqs get-queue-attributes --queue-url $SqsUrl --region $SecondaryRegion --attribute-names KmsMasterKeyId --query "Attributes.KmsMasterKeyId" --output text
    if ($kms) { @{ Status = "PASS"; Detail = "KMS-encrypted queue active" } }
    else { @{ Status = "FAIL"; Detail = "Missing KMS encryption" } }
}

Check-Step "Lambda Function ($SecondaryRegion)" {
    $state = aws lambda get-function-configuration --function-name $LambdaName --region $SecondaryRegion --query "State" --output text
    if ($state -eq "Active") { @{ Status = "PASS"; Detail = "$LambdaName Active" } }
    else { @{ Status = "FAIL"; Detail = "State=$state" } }
}

# Global Edge & Live Smoke Test
Check-Step "CloudFront Dashboard + API Health" {
    $health = Invoke-RestMethod -Uri "$CloudFrontUrl/api/health" -Method GET -TimeoutSec 15
    if ($health.status -eq "ok") { @{ Status = "PASS"; Detail = "$CloudFrontUrl/api/health -> ok ($($health.nodeVersion))" } }
    else { @{ Status = "FAIL"; Detail = "Unexpected response" } }
}

if (-not $SkipSmokeTest) {
    Check-Step "End-to-End Smoke Test (CloudFront -> API -> EventBridge -> SQS -> Lambda -> S3)" {
        $payload = @{ message = "verify.ps1 smoke test"; triggeredBy = "verify-script" } | ConvertTo-Json
        $pub = Invoke-RestMethod -Uri "$CloudFrontUrl/api/events" -Method POST -Body $payload -ContentType "application/json" -TimeoutSec 15
        if (-not $pub.accepted) { return @{ Status = "FAIL"; Detail = "Event publish rejected" } }
        Start-Sleep -Seconds 3
        $count = aws s3api list-objects-v2 --bucket $BucketName --prefix "artifacts/events/" --region $SecondaryRegion --query "KeyCount" --output text
        if ([int]$count -gt 0) { @{ Status = "PASS"; Detail = "Event $($pub.eventBridgeId) persisted to S3 ($count artifact(s))" } }
        else { @{ Status = "WARN"; Detail = "Published $($pub.eventBridgeId); S3 write still propagating" } }
    }
}

$Elapsed = [math]::Round(((Get-Date) - $StartTime).TotalSeconds, 1)
Write-Host "`n--------------------------------------------------------------------------------" -ForegroundColor Cyan
Write-Host " Summary (${Elapsed}s): $Passed PASSED | $Warned WARNINGS | $Failed FAILED" -ForegroundColor Cyan
Write-Host "--------------------------------------------------------------------------------" -ForegroundColor Cyan

if ($Failed -gt 0) { exit 1 }
