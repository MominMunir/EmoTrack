# Shared transport implementation; use Update-Backend.ps1 or Restore-Backend.ps1.
function Invoke-DeploymentCommand {
    param([string]$Command, [string[]]$Arguments)
    # Windows PowerShell 5.1 can treat native stderr as terminating errors even
    # for successful SSH commands. Stream it normally and check the exit code.
    $savedPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $Command @Arguments
        $resultCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $savedPreference
    }
    if ($resultCode -ne 0) {
        throw "$Command failed (exit $resultCode). See output above. No further deployment steps were run."
    }
}

function Invoke-BackendDeployment {
    param(
        [ValidateSet('update', 'restore')][string]$Action,
        [string]$ServerAddress,
        [string]$KeyPath,
        [switch]$InstallDependencies,
        [System.Management.Automation.PSCmdlet]$Caller
    )
    $projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
    $helper = Join-Path $PSScriptRoot 'release_manager.py'
    foreach ($command in @('ssh', 'scp', 'tar')) {
        if (-not (Get-Command $command -ErrorAction SilentlyContinue)) {
            throw "Required command not found: $command. Install Windows OpenSSH / tar first."
        }
    }
    if (-not (Test-Path -LiteralPath $KeyPath -PathType Leaf)) {
        throw "SSH key not found: $KeyPath. Supply -KeyPath with your PEM path."
    }
    $keyFile = (Resolve-Path -LiteralPath $KeyPath).Path
    $description = if ($Action -eq 'update') {
        'Upload backend source only, test a separate release, restart emotrack, and automatically restore on failed readiness'
    } else {
        'Restore the previous backend release and restart emotrack'
    }
    if (-not $Caller.ShouldProcess("ubuntu@$ServerAddress", $description)) { return }

    $releaseId = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 12)
    $remoteHelper = "/home/ubuntu/emotrack-deploy-$releaseId.py"
    $remoteArchive = "/home/ubuntu/emotrack-deploy-$releaseId.tar.gz"
    $sshOptions = @('-i', $keyFile, '-o', 'ConnectTimeout=15', '-o', 'ConnectionAttempts=3',
        '-o', 'ServerAliveInterval=15', '-o', 'ServerAliveCountMax=4')
    $target = "ubuntu@$ServerAddress"
    $temporaryDirectory = $null
    try {
        if ($Action -eq 'update') {
            # Strict upload allowlist: no .env, credentials, models, caches, or deploy configs.
            $backendRoot = Join-Path $projectRoot 'backend'
            $files = @(Get-ChildItem -LiteralPath $backendRoot -File | Where-Object {
                $_.Extension -eq '.py' -or $_.Name -in @('requirements.txt', 'requirements-server.txt', 'freecbt_en_cache.json')
            })
            $files += @(Get-ChildItem -LiteralPath (Join-Path $backendRoot 'tests') -File -Filter '*.py')
            if ($files | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }) {
                throw 'Backend upload files must not be symlinks/reparse points.'
            }
            $relativeFiles = @($files | ForEach-Object { $_.FullName.Substring($projectRoot.Length + 1).Replace('\', '/') })
            $temporaryDirectory = Join-Path ([IO.Path]::GetTempPath()) "emotrack-deploy-$releaseId"
            New-Item -ItemType Directory -Path $temporaryDirectory | Out-Null
            $archive = Join-Path $temporaryDirectory 'backend.tar.gz'
            Write-Host 'Packaging backend Python files, tests, requirements, and the CBT cache (no secrets/models).'
            Invoke-DeploymentCommand -Command 'tar' -Arguments (@('-czf', $archive, '-C', $projectRoot) + $relativeFiles)
            Invoke-DeploymentCommand -Command 'scp' -Arguments ($sshOptions + @($archive, "${target}:$remoteArchive"))
        }
        Invoke-DeploymentCommand -Command 'scp' -Arguments ($sshOptions + @($helper, "${target}:$remoteHelper"))
        # Fixed, validated paths only; no passwords/tokens are placed on command lines.
        $remoteCommand = "/home/ubuntu/emotrack/.venv/bin/python $remoteHelper $Action --release $releaseId"
        if ($Action -eq 'update') { $remoteCommand += " --archive $remoteArchive" }
        if ($InstallDependencies) { $remoteCommand += ' --install-dependencies' }
        Write-Host "$Action on $ServerAddress. Keep this terminal open until completion."
        Invoke-DeploymentCommand -Command 'ssh' -Arguments ($sshOptions + @($target, $remoteCommand))
        Write-Host 'Next: test signed-in voice, text explanation and CBT in the app over HTTPS.'
    } finally {
        if ($temporaryDirectory) {
            # Delete only the exact generated local archive and its now-empty directory.
            $archivePath = Join-Path $temporaryDirectory 'backend.tar.gz'
            if (Test-Path -LiteralPath $archivePath) { Remove-Item -LiteralPath $archivePath }
            Remove-Item -LiteralPath $temporaryDirectory -ErrorAction SilentlyContinue
        }
    }
}
