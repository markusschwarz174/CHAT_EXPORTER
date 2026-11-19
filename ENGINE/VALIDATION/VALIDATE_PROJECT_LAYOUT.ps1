[CmdletBinding()]
param(
    [string]$ProjectRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $ProjectRoot).Path
$failures = [Collections.Generic.List[object]]::new()

function Add-Failure([string]$Code, [string]$Detail) {
    $script:failures.Add([ordered]@{ code = $Code; detail = $Detail })
}

$allowedRootFiles = @('AGENTS.md', 'CHAT_EXPORTER.ps1', 'CLAUDE.md', 'README.md', 'VERSION')
$requiredDirectories = @('ENGINE', 'EXPORTER_ANTHROPIC', 'EXPORTER_OPENAI', 'EXPORTER_OPENAI_CLOUD')
$allowedRootDirectories = @($requiredDirectories) + @('90_Papierkorb', '95_CHATS_EXPORTED', '99_ARCHIVE')
# Git-Verwaltung ist erlaubt, aber keine Pflicht
$optionalRootFiles = @('.gitignore')
$optionalRootDirectories = @('.git')

foreach ($name in $allowedRootFiles) {
    if (-not (Test-Path -LiteralPath (Join-Path $root $name) -PathType Leaf)) { Add-Failure 'ROOT_FILE_MISSING' $name }
}
foreach ($name in $requiredDirectories) {
    if (-not (Test-Path -LiteralPath (Join-Path $root $name) -PathType Container)) { Add-Failure 'DIRECTORY_MISSING' $name }
}

foreach ($file in Get-ChildItem -LiteralPath $root -File -Force) {
    if ($file.Name -notin ($allowedRootFiles + $optionalRootFiles)) { Add-Failure 'ROOT_FILE_NOT_ALLOWED' $file.Name }
}
foreach ($directory in Get-ChildItem -LiteralPath $root -Directory -Force) {
    if ($directory.Name -notin ($allowedRootDirectories + $optionalRootDirectories)) { Add-Failure 'ROOT_DIRECTORY_NOT_ALLOWED' $directory.Name }
}

$forbiddenPatterns = @('*.tmp', '*.temp', '*.bak', '*.log', '*.jsonl', '.codex-session-snapshot-*')
foreach ($pattern in $forbiddenPatterns) {
    foreach ($item in Get-ChildItem -LiteralPath $root -Force -Filter $pattern) { Add-Failure 'ROOT_WORKFILE_FOUND' $item.Name }
}

$requiredFiles = @(
    'ENGINE\BUILDERS\BUILD_CODEX_CHAT_EXPORT.ps1',
    'ENGINE\BUILDERS\BUILD_CLAUDE_CHAT_EXPORT.ps1',
    'ENGINE\VALIDATION\VERIFY_CHAT_ARCHIVE.ps1',
    'ENGINE\VALIDATION\CLEANUP_BUILDER_WORKFILES.ps1',
    'ENGINE\SPECS\EXPORT_GATE.md',
    'ENGINE\TESTS\TEST_CHAT_EXPORTER.ps1',
    'ENGINE\BUILDERS\EXPORT_NAMES.ps1',
    'EXPORTER_OPENAI\LOCAL_SESSION_EXPORTER.ps1',
    'EXPORTER_ANTHROPIC\README.md',
    'EXPORTER_OPENAI_CLOUD\CHAT_EXPORTER_CLOUD.zip'
)
foreach ($relative in $requiredFiles) {
    if (-not (Test-Path -LiteralPath (Join-Path $root $relative) -PathType Leaf)) { Add-Failure 'PROJECT_FILE_MISSING' $relative }
}

$report = [ordered]@{
    schema_version = '1.0.0'
    checked_at_utc = [DateTime]::UtcNow.ToString('o')
    project_root = $root
    result = if ($failures.Count -eq 0) { 'PASS' } else { 'FAIL' }
    root_file_count = @(Get-ChildItem -LiteralPath $root -File -Force).Count
    root_directory_count = @(Get-ChildItem -LiteralPath $root -Directory -Force).Count
    failures = @($failures)
}
$report | ConvertTo-Json -Depth 8
if ($failures.Count -gt 0) { throw "LAYOUT_VALIDATION_FAIL: $($failures.Count) Fehler im CHAT_EXPORTER-Layout." }
