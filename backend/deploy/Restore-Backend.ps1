# Restores the last successful release (or an interrupted update).
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9.-]*$')]
    [string]$ServerAddress,
    [Parameter(Mandatory)]
    [string]$KeyPath
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Deployment.Common.ps1"
Invoke-BackendDeployment -Action restore -ServerAddress $ServerAddress -KeyPath $KeyPath -Caller $PSCmdlet
