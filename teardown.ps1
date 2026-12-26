<#
.SYNOPSIS
    Single-command teardown for ForceGuard Tiny (2-Region AWS Demo, ~4-6 min).
.EXAMPLE
    .\teardown.ps1 -Force
    .\teardown.ps1 -DryRun
#>
[CmdletBinding(PositionalBinding = $true)]
param (
    [Parameter(Position = 0)]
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
$ScriptPath = Join-Path $PSScriptRoot "scripts\teardown.ps1"
& $ScriptPath @PSBoundParameters
exit $LASTEXITCODE
