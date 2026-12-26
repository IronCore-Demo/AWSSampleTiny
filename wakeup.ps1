<#
.SYNOPSIS
    Wakes ForceGuard Tiny from SLEEP mode (~60-90 sec) & waits for SSM Online.
.EXAMPLE
    .\wakeup.ps1
#>
[CmdletBinding(PositionalBinding = $true)]
param (
    [Parameter(Position = 0)]
    [ValidateSet("dev", "stage", "prod")]
    [string]$Environment = "dev",

    [switch]$SkipSsmWait,
    [string]$AwsProfile = "",
    [string]$PrimaryRegion = "us-east-1"
)

$ErrorActionPreference = "Stop"
$ScriptPath = Join-Path $PSScriptRoot "scripts\wakeup.ps1"
& $ScriptPath @PSBoundParameters
exit $LASTEXITCODE
