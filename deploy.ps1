<#
.SYNOPSIS
    Single-command deployment for ForceGuard Tiny (2-Region AWS Demo, ~4-6 min).
.EXAMPLE
    .\deploy.ps1 -AutoApprove
#>
[CmdletBinding(PositionalBinding = $true)]
param (
    [Parameter(Position = 0)]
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
$ScriptPath = Join-Path $PSScriptRoot "scripts\deploy.ps1"
& $ScriptPath @PSBoundParameters
exit $LASTEXITCODE
