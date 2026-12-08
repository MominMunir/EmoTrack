# Run from PowerShell on Windows. Does not build the mobile app.
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9.-]*$')]
    [string]$ServerAddress,
    [Parameter(Mandatory)]
    [string]$KeyPath,
    [switch]$InstallDependencies
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Deployment.Common.ps1"
Invoke-BackendDeployment -Action update -ServerAddress $ServerAddress -KeyPath $KeyPath `
    -InstallDependencies:$InstallDependencies -Caller $PSCmdlet
