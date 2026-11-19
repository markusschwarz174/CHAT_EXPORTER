[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('chat-export-layout-test-' + [guid]::NewGuid().ToString('N'))

try {
    foreach ($directory in @('ENGINE','EXPORTER_ANTHROPIC','EXPORTER_OPENAI','EXPORTER_OPENAI_CLOUD')) {
        [void][IO.Directory]::CreateDirectory((Join-Path $testRoot $directory))
    }
    foreach ($file in @('AGENTS.md','CHAT_EXPORTER.ps1','CLAUDE.md','README.md','VERSION','ENGINE\BUILDERS\BUILD_CODEX_CHAT_EXPORT.ps1','ENGINE\BUILDERS\BUILD_CLAUDE_CHAT_EXPORT.ps1','ENGINE\BUILDERS\EXPORT_NAMES.ps1','ENGINE\VALIDATION\VERIFY_CHAT_ARCHIVE.ps1','ENGINE\VALIDATION\CLEANUP_BUILDER_WORKFILES.ps1','ENGINE\SPECS\EXPORT_GATE.md','ENGINE\TESTS\TEST_CHAT_EXPORTER.ps1','EXPORTER_OPENAI\LOCAL_SESSION_EXPORTER.ps1','EXPORTER_ANTHROPIC\README.md','EXPORTER_OPENAI_CLOUD\CHAT_EXPORTER_CLOUD.zip')) {
        $path = Join-Path $testRoot $file
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $path))
        [IO.File]::WriteAllText($path, 'fixture', [Text.UTF8Encoding]::new($false))
    }
    $cleanup = Join-Path $projectRoot 'ENGINE\VALIDATION\CLEANUP_BUILDER_WORKFILES.ps1'
    $validator = Join-Path $projectRoot 'ENGINE\VALIDATION\VALIDATE_PROJECT_LAYOUT.ps1'
    $cleanLayout = (& $validator -ProjectRoot $testRoot | Out-String) | ConvertFrom-Json
    $cleanResult = (& $cleanup -ProjectRoot $testRoot | Out-String) | ConvertFrom-Json
    if ($cleanLayout.result -ne 'PASS' -or $cleanResult.moved_count -ne 0) { throw 'Leeres Arbeitslayout muss ohne lokale Laufzeitordner gültig sein.' }
    foreach ($optionalFolder in @('90_Papierkorb', '99_ARCHIVE', 'ENGINE/OUTPUT')) {
        if (Test-Path -LiteralPath (Join-Path $testRoot $optionalFolder)) { throw "Leerer Lauf hat $optionalFolder angelegt." }
    }
    [IO.File]::WriteAllText((Join-Path $testRoot 'builder-leftover.tmp'), 'trash', [Text.UTF8Encoding]::new($false))
    $misplacedExport = Join-Path $testRoot 'SMOKE_GPT261014_EXP261014_1745'
    [void][IO.Directory]::CreateDirectory($misplacedExport)
    [IO.File]::WriteAllText((Join-Path $misplacedExport 'CHAT_EXPORT.md'), 'fixture', [Text.UTF8Encoding]::new($false))

    $result = (& $cleanup -ProjectRoot $testRoot | Out-String) | ConvertFrom-Json
    if ($result.moved_count -ne 2) { throw "Cleanup erwartete 2 Verschiebungen, erhielt $($result.moved_count)." }
    if (-not (Test-Path -LiteralPath (Join-Path $testRoot '90_Papierkorb\AUTO_CLEANUP\builder-leftover.tmp') -PathType Leaf)) { throw 'Arbeitsdatei landete nicht in 90_Papierkorb.' }
    if (-not (Test-Path -LiteralPath (Join-Path $testRoot 'ENGINE\OUTPUT\EXPORTS\SMOKE_GPT261014_EXP261014_1745') -PathType Container)) { throw 'Fehlplatziertes Archiv landete nicht in ENGINE/OUTPUT.' }
    $layout = (& $validator -ProjectRoot $testRoot | Out-String) | ConvertFrom-Json
    if ($layout.result -ne 'PASS') { throw 'Layout nach Cleanup ist nicht sauber.' }
    Write-Output 'CHAT_EXPORTER layout cleanup: PASS'
}
finally {
    if (Test-Path -LiteralPath $testRoot) { Remove-Item -LiteralPath $testRoot -Recurse -Force }
}
