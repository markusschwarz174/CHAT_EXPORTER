[CmdletBinding()]
param(
    [string]$ProjectRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $ProjectRoot).Path
$paperRoot = Join-Path $root '90_Papierkorb\AUTO_CLEANUP'
$exportRoot = Join-Path $root 'ENGINE\OUTPUT\EXPORTS'
$moved = [Collections.Generic.List[object]]::new()
$stamp = [DateTime]::UtcNow.ToString('yyyyMMdd_HHmmssfff')

function Get-UniqueTarget([string]$Directory, [string]$Name) {
    $candidate = Join-Path $Directory $Name
    if (-not (Test-Path -LiteralPath $candidate)) { return $candidate }
    return Join-Path $Directory ($stamp + '_' + $Name)
}

$workPatterns = @('*.tmp', '*.temp', '*.bak', '*.log', '*.jsonl', '.codex-session-snapshot-*')
foreach ($pattern in $workPatterns) {
    foreach ($item in @(Get-ChildItem -LiteralPath $root -File -Force -Filter $pattern)) {
        [void][IO.Directory]::CreateDirectory($paperRoot)
        $target = Get-UniqueTarget $paperRoot $item.Name
        Move-Item -LiteralPath $item.FullName -Destination $target
        $moved.Add([ordered]@{ kind = 'WORKFILE_TO_PAPIERKORB'; source = $item.FullName; destination = $target })
    }
}

foreach ($directory in @(Get-ChildItem -LiteralPath $root -Directory -Force)) {
    if ($directory.Name -match '_(GPT|CODEX|CLAUDE)\d{6}_EXP\d{6}(_\d{4})?(_R\d{2})?$') {
        [void][IO.Directory]::CreateDirectory($exportRoot)
        $target = Get-UniqueTarget $exportRoot $directory.Name
        Move-Item -LiteralPath $directory.FullName -Destination $target
        $moved.Add([ordered]@{ kind = 'EXPORT_TO_BUILDER_OUTPUTS'; source = $directory.FullName; destination = $target })
    }
}

[ordered]@{
    schema_version = '1.0.0'
    result = 'PASS'
    moved_count = $moved.Count
    moved = @($moved)
} | ConvertTo-Json -Depth 8
