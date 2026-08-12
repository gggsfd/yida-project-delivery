[CmdletBinding()]
param(
    [ValidateSet('Check', 'Install')]
    [string]$Mode = 'Check',

    [ValidateSet('Codex', 'Kimi')]
    [string[]]$Targets = @('Codex', 'Kimi'),

    [switch]$Force
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$skillName = 'yida-project-delivery'
$sourcePath = [System.IO.Path]::GetFullPath((Join-Path $repoRoot "skills\$skillName"))
$stateRoot = Join-Path $repoRoot '.state'
$statePath = Join-Path $stateRoot 'install-state.json'
$backupRoot = Join-Path $stateRoot 'backups'
$validateScript = Join-Path $PSScriptRoot 'validate-skills.ps1'

$targetMap = @{
    Codex = 'C:\Users\123\.codex\skills\yida-project-delivery'
    Kimi  = 'C:\Users\123\.kimi\skills\yida-project-delivery'
}

function Get-TreeInfo {
    param([Parameter(Mandatory)][string]$Path)

    $root = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        return $null
    }

    $entries = [ordered]@{}
    $lines = [System.Collections.Generic.List[string]]::new()
    Get-ChildItem -LiteralPath $root -Recurse -File -Force |
        Sort-Object FullName |
        ForEach-Object {
            $relative = $_.FullName.Substring($root.Length).TrimStart('\').Replace('\', '/')
            $fileHash = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
            $entries[$relative] = $fileHash
            $lines.Add("$relative`t$fileHash")
        }

    $payload = [System.Text.Encoding]::UTF8.GetBytes(($lines -join "`n"))
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $treeHash = ([System.BitConverter]::ToString($sha.ComputeHash($payload))).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $sha.Dispose()
    }

    [pscustomobject]@{
        TreeHash = $treeHash
        Files    = $entries
        Count    = $entries.Count
    }
}

function Read-InstallState {
    if (-not (Test-Path -LiteralPath $statePath -PathType Leaf)) {
        return $null
    }
    Get-Content -LiteralPath $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
}

function Get-TargetStatus {
    param(
        [Parameter(Mandatory)][string]$TargetName,
        [Parameter(Mandatory)][string]$TargetPath,
        [Parameter(Mandatory)]$SourceInfo,
        $State
    )

    $targetInfo = Get-TreeInfo -Path $TargetPath
    if (-not $targetInfo) {
        return [pscustomobject]@{ Name = $TargetName; Path = $TargetPath; Status = 'Missing'; TreeInfo = $null }
    }
    if ($targetInfo.TreeHash -eq $SourceInfo.TreeHash) {
        return [pscustomobject]@{ Name = $TargetName; Path = $TargetPath; Status = 'Synchronized'; TreeInfo = $targetInfo }
    }

    $lastHash = $null
    if ($State -and $State.targets -and $State.targets.PSObject.Properties.Name -contains $TargetName) {
        $lastHash = $State.targets.$TargetName.treeHash
    }
    $status = if ($lastHash -and $targetInfo.TreeHash -eq $lastHash) { 'UpdateAvailable' } else { 'Drifted' }
    [pscustomobject]@{ Name = $TargetName; Path = $TargetPath; Status = $status; TreeInfo = $targetInfo }
}

function Assert-SafeTargetPath {
    param(
        [Parameter(Mandatory)][string]$TargetName,
        [Parameter(Mandatory)][string]$TargetPath
    )

    $resolved = [System.IO.Path]::GetFullPath($TargetPath).TrimEnd('\')
    $expected = [System.IO.Path]::GetFullPath($targetMap[$TargetName]).TrimEnd('\')
    if (-not [string]::Equals($resolved, $expected, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing unexpected target path: $resolved"
    }
}

function Backup-Target {
    param(
        [Parameter(Mandatory)][string]$TargetName,
        [Parameter(Mandatory)][string]$TargetPath
    )

    if (-not (Test-Path -LiteralPath $TargetPath -PathType Container)) {
        return
    }

    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmssfff'
    $targetBackupRoot = Join-Path $backupRoot $TargetName
    $backupPath = Join-Path $targetBackupRoot "$skillName-$timestamp"
    New-Item -ItemType Directory -Force -Path $targetBackupRoot | Out-Null
    Copy-Item -LiteralPath $TargetPath -Destination $backupPath -Recurse -Force

    Get-ChildItem -LiteralPath $targetBackupRoot -Directory |
        Sort-Object Name -Descending |
        Select-Object -Skip 3 |
        ForEach-Object {
            $candidate = [System.IO.Path]::GetFullPath($_.FullName)
            $safeRoot = [System.IO.Path]::GetFullPath($targetBackupRoot).TrimEnd('\') + '\'
            if (-not $candidate.StartsWith($safeRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw "Refusing to remove backup outside safe root: $candidate"
            }
            Remove-Item -LiteralPath $candidate -Recurse -Force
        }
}

& $validateScript -SkillPath $sourcePath
$sourceInfo = Get-TreeInfo -Path $sourcePath
$state = Read-InstallState
$statuses = foreach ($targetName in $Targets) {
    Get-TargetStatus -TargetName $targetName -TargetPath $targetMap[$targetName] -SourceInfo $sourceInfo -State $state
}

$statuses | Select-Object Name, Status, Path | Format-Table -AutoSize

if ($Mode -eq 'Check') {
    if ($statuses.Status -contains 'Drifted' -or $statuses.Status -contains 'UpdateAvailable' -or $statuses.Status -contains 'Missing') {
        exit 2
    }
    exit 0
}

$drifted = $statuses | Where-Object Status -eq 'Drifted'
if ($drifted -and -not $Force) {
    $names = ($drifted.Name -join ', ')
    throw "Installed copy has untracked local changes: $names. Review it, then rerun with -Force only if overwriting is intended."
}

New-Item -ItemType Directory -Force -Path $stateRoot | Out-Null
New-Item -ItemType Directory -Force -Path $backupRoot | Out-Null

foreach ($target in $statuses) {
    if ($target.Status -eq 'Synchronized') {
        continue
    }

    Assert-SafeTargetPath -TargetName $target.Name -TargetPath $target.Path
    $targetParent = Split-Path -Parent $target.Path
    New-Item -ItemType Directory -Force -Path $targetParent | Out-Null
    $stagePath = Join-Path $targetParent ("$skillName.staging." + [guid]::NewGuid().ToString('N'))

    try {
        Copy-Item -LiteralPath $sourcePath -Destination $stagePath -Recurse -Force
        & $validateScript -SkillPath $stagePath

        Backup-Target -TargetName $target.Name -TargetPath $target.Path
        if (Test-Path -LiteralPath $target.Path) {
            Remove-Item -LiteralPath $target.Path -Recurse -Force
        }
        Move-Item -LiteralPath $stagePath -Destination $target.Path

        $installedInfo = Get-TreeInfo -Path $target.Path
        if ($installedInfo.TreeHash -ne $sourceInfo.TreeHash) {
            throw "Post-install hash mismatch for $($target.Name)"
        }
        Write-Host "INSTALLED: $($target.Name) -> $($target.Path)"
    }
    finally {
        if (Test-Path -LiteralPath $stagePath) {
            Remove-Item -LiteralPath $stagePath -Recurse -Force
        }
    }
}

$gitCommit = $null
try {
    $gitCommit = (& git -C $repoRoot rev-parse HEAD 2>$null).Trim()
}
catch {
    $gitCommit = $null
}

$targetState = [ordered]@{}
foreach ($targetName in @('Codex', 'Kimi')) {
    $targetInfo = Get-TreeInfo -Path $targetMap[$targetName]
    if ($targetInfo) {
        $targetState[$targetName] = [ordered]@{
            path = $targetMap[$targetName]
            treeHash = $targetInfo.TreeHash
        }
    }
}

$newState = [ordered]@{
    skill = $skillName
    sourcePath = $sourcePath
    sourceTreeHash = $sourceInfo.TreeHash
    sourceGitCommit = $gitCommit
    installedAt = (Get-Date).ToString('o')
    targets = $targetState
}
$newState | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $statePath -Encoding UTF8

Write-Host "DONE: source hash $($sourceInfo.TreeHash)"

