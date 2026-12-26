<#
.SYNOPSIS
    Puts ForceGuard Tiny into SLEEP mode (~30-60 sec) -> ~$2.98/mo standing cost.
.EXAMPLE
    .\sleep.ps1
#>
[CmdletBinding(PositionalBinding = $true)]
param (
    [Parameter(Position = 0)]
    [ValidateSet("dev", "stage", "prod")]
    [string]$Environment = "dev",

    [string]$AwsProfile = "",
    [string]$PrimaryRegion = "us-east-1"
)

$ErrorActionPreference = "Stop"
$ScriptPath = Join-Path $PSScriptRoot "scripts\sleep.ps1"
& $ScriptPath @PSBoundParameters
exit $LASTEXITCODE
