[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'install-skills.ps1') -Mode Check
exit $LASTEXITCODE

