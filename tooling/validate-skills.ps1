[CmdletBinding()]
param(
    [string]$SkillPath
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($SkillPath)) {
    $SkillPath = Join-Path $repoRoot 'skills\yida-project-delivery'
}
$SkillPath = [System.IO.Path]::GetFullPath($SkillPath)

if (-not (Test-Path -LiteralPath $SkillPath -PathType Container)) {
    throw "Skill directory does not exist: $SkillPath"
}

$requiredFiles = @(
    'SKILL.md',
    'agents\openai.yaml'
)
foreach ($relativePath in $requiredFiles) {
    $fullPath = Join-Path $SkillPath $relativePath
    if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
        throw "Required file is missing: $fullPath"
    }
}

$forbiddenNames = @(
    '.env',
    'id_rsa',
    'id_ed25519',
    'auth-token-public.json',
    'cookies.json'
)
$forbidden = Get-ChildItem -LiteralPath $SkillPath -Recurse -Force -File |
    Where-Object { $forbiddenNames -contains $_.Name }
if ($forbidden) {
    $names = ($forbidden.FullName -join ', ')
    throw "Potential secret files found in skill tree: $names"
}

$skillMarkdown = Get-Content -LiteralPath (Join-Path $SkillPath 'SKILL.md') -Raw -Encoding UTF8
$relativeLinks = [regex]::Matches($skillMarkdown, '\]\((?!https?://|#|/)([^)]+)\)')
foreach ($match in $relativeLinks) {
    $relativeTarget = $match.Groups[1].Value.Split('#')[0]
    if ([string]::IsNullOrWhiteSpace($relativeTarget)) {
        continue
    }
    $resolved = Join-Path $SkillPath $relativeTarget
    if (-not (Test-Path -LiteralPath $resolved)) {
        throw "Broken relative link in SKILL.md: $relativeTarget"
    }
}

$validator = 'C:\Users\123\.codex\skills\.system\skill-creator\scripts\quick_validate.py'
if (-not (Test-Path -LiteralPath $validator -PathType Leaf)) {
    throw "skill-creator validator was not found: $validator"
}

$pythonCandidates = @(
    'D:\anaconda3\python.exe',
    'python.exe'
)
$python = $null
foreach ($candidate in $pythonCandidates) {
    if ([System.IO.Path]::IsPathRooted($candidate)) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            $python = $candidate
            break
        }
    }
    else {
        $command = Get-Command $candidate -ErrorAction SilentlyContinue
        if ($command) {
            $python = $command.Source
            break
        }
    }
}
if (-not $python) {
    throw 'Python is required to run the skill-creator validator.'
}

$previousPythonUtf8 = $env:PYTHONUTF8
try {
    $env:PYTHONUTF8 = '1'
    & $python $validator $SkillPath
    if ($LASTEXITCODE -ne 0) {
        throw "skill-creator validation failed with exit code $LASTEXITCODE"
    }
}
finally {
    $env:PYTHONUTF8 = $previousPythonUtf8
}

Write-Host "PASS: $SkillPath"

