[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$required = @(
    (Join-Path $projectRoot 'CHAT_EXPORTER.ps1'),
    (Join-Path $projectRoot 'ENGINE/BUILDERS/EXPORT_NAMES.ps1'),
    (Join-Path $PSScriptRoot 'TEST_EXPORT_TITLES.ps1'),
    (Join-Path $projectRoot 'ENGINE\BUILDERS\BUILD_CODEX_CHAT_EXPORT.ps1'),
    (Join-Path $projectRoot 'ENGINE\BUILDERS\BUILD_CLAUDE_CHAT_EXPORT.ps1'),
    (Join-Path $projectRoot 'ENGINE\VALIDATION\VERIFY_CHAT_ARCHIVE.ps1'),
    (Join-Path $projectRoot 'ENGINE\VALIDATION\VALIDATE_PROJECT_LAYOUT.ps1'),
    (Join-Path $projectRoot 'ENGINE\VALIDATION\CLEANUP_BUILDER_WORKFILES.ps1'),
    (Join-Path $projectRoot 'ENGINE\TESTS\TEST_LAYOUT_CLEANUP.ps1'),
    (Join-Path $projectRoot 'ENGINE\TESTS\TEST_CLAUDE_EXPORT.ps1'),
    (Join-Path $projectRoot 'EXPORTER_OPENAI\LOCAL_SESSION_EXPORTER.ps1'),
    (Join-Path $projectRoot 'EXPORTER_OPENAI\TEST_LOCAL_SESSION_EXPORTER.ps1'),
    (Join-Path $projectRoot 'EXPORTER_OPENAI\TEST_FRAGMENTED_SESSION_EXPORTER.ps1'),
    (Join-Path $projectRoot 'EXPORTER_OPENAI\TEST_CONTAMINATED_SESSION_EXPORTER.ps1')
    (Join-Path $projectRoot 'EXPORTER_OPENAI\ORCHESTRATED_CHAT\ORCHESTRATED_CHAT_MODE.ps1')
    (Join-Path $projectRoot 'EXPORTER_OPENAI\ORCHESTRATED_CHAT\TEST_ORCHESTRATED_CHAT_MODE.ps1')
)

foreach ($path in $required) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Erforderliche Projektdatei fehlt: $path"
    }

    $tokens = $null
    $errors = $null
    [void][Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) {
        throw "PowerShell-Syntaxfehler in ${path}: $($errors[0].Message)"
    }
}

$null = & (Join-Path $projectRoot 'ENGINE\VALIDATION\VALIDATE_PROJECT_LAYOUT.ps1') -ProjectRoot $projectRoot
$engineRoot = Join-Path $projectRoot 'EXPORTER_OPENAI'
& (Join-Path $engineRoot 'TEST_LOCAL_SESSION_EXPORTER.ps1')
& (Join-Path $engineRoot 'TEST_FRAGMENTED_SESSION_EXPORTER.ps1')
& (Join-Path $engineRoot 'TEST_CONTAMINATED_SESSION_EXPORTER.ps1')
& (Join-Path $engineRoot 'ORCHESTRATED_CHAT\TEST_ORCHESTRATED_CHAT_MODE.ps1')
& (Join-Path $PSScriptRoot 'TEST_EXPORT_TITLES.ps1')
& (Join-Path $PSScriptRoot 'TEST_EXPORT_GATE.ps1')
& (Join-Path $PSScriptRoot 'TEST_LAYOUT_CLEANUP.ps1')
& (Join-Path $PSScriptRoot 'TEST_CLAUDE_EXPORT.ps1')
$null = & (Join-Path $projectRoot 'ENGINE\VALIDATION\CLEANUP_BUILDER_WORKFILES.ps1') -ProjectRoot $projectRoot
$null = & (Join-Path $projectRoot 'ENGINE\VALIDATION\VALIDATE_PROJECT_LAYOUT.ps1') -ProjectRoot $projectRoot

Write-Output 'CHAT_EXPORTER integration: PASS'
