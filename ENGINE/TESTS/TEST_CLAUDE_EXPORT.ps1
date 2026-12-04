[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('chat-export-claude-test-' + [guid]::NewGuid().ToString('N'))

try {
    [void][IO.Directory]::CreateDirectory($testRoot)
    $outputFile = Join-Path $testRoot 'ERGEBNIS.md'
    [IO.File]::WriteAllText($outputFile, 'fixture output', [Text.UTF8Encoding]::new($false))

    # Bewusst gemischt: aeltere Eintraege mit isSidechain/isMeta, neuere ohne.
    # Genau das hat unter StrictMode Latest den Export abgebrochen.
    $records = @(
        [ordered]@{ type = 'custom-title'; customTitle = 'Claude Smoke Test' },
        [ordered]@{ type = 'user'; isSidechain = $false; isMeta = $false; timestamp = '2026-10-26T08:00:00.000Z'; origin = @{ kind = 'human' }; message = @{ role = 'user'; content = 'Erste Frage' } },
        [ordered]@{ type = 'assistant'; timestamp = '2026-10-26T08:00:05.000Z'; message = @{ model = 'claude-opus-5-5'; content = @(@{ type = 'text'; text = 'Ich schreibe die Datei.' }, @{ type = 'tool_use'; name = 'Write'; input = @{ file_path = $outputFile; content = 'x' } }) } },
        [ordered]@{ type = 'user'; timestamp = '2026-10-26T08:00:06.000Z'; message = @{ role = 'user'; content = @(@{ type = 'tool_result'; content = 'ok' }) } },
        [ordered]@{ type = 'assistant'; timestamp = '2026-10-26T08:00:07.000Z'; message = @{ model = 'claude-opus-5-5'; content = @(@{ type = 'text'; text = 'Fertig.' }) } },
        [ordered]@{ type = 'attachment'; timestamp = '2026-10-26T08:01:00.000Z'; attachment = @{ type = 'queued_command'; commandMode = 'prompt'; prompt = 'Nachgeschoben' } },
        [ordered]@{ type = 'user'; timestamp = '2026-10-26T08:02:00.000Z'; origin = @{ kind = 'human' }; message = @{ role = 'user'; content = 'Bitte exportieren' } }
    )
    $sessionPath = Join-Path $testRoot 'smoke-session.jsonl'
    $lines = @($records | ForEach-Object { $_ | ConvertTo-Json -Depth 10 -Compress })
    [IO.File]::WriteAllLines($sessionPath, $lines, [Text.UTF8Encoding]::new($false))

    $entry = Join-Path $projectRoot 'CHAT_EXPORTER.ps1'
    $targetBase = Join-Path $testRoot 'EXPORTS'
    [void][IO.Directory]::CreateDirectory($targetBase)

    $precheck = (& $entry -Mode Preflight -ExportMode ClaudeArchive -Approval "OK – Zielordner: $targetBase" -SessionPath $sessionPath -DryRun | Out-String) | ConvertFrom-Json
    if ($precheck.gate -ne 'PRECHECK' -or $precheck.result -ne 'READY') { throw "Claude-PRECHECK lieferte gate=$($precheck.gate) result=$($precheck.result)." }
    if ($precheck.statistics.messages_total -ne 5) { throw "Claude-PRECHECK erwartete 5 Nachrichten, erhielt $($precheck.statistics.messages_total)." }

    $final = (& $entry -Mode Preflight -ExportMode ClaudeArchive -Approval "OK – Zielordner: $targetBase" -SessionPath $sessionPath | Out-String) | ConvertFrom-Json
    if ($final.gate -ne 'FINAL' -or $final.result -ne 'PASS') { throw "Claude-Export lieferte gate=$($final.gate) result=$($final.result)." }
    if (-not $final.proposed_sidebar_name.StartsWith('X_CLAUDE_SMOKE_TEST_CLAUDE261026_EXP')) { throw "Unerwarteter Namensvorschlag: $($final.proposed_sidebar_name)" }
    if ($final.outputs_copied -ne 1) { throw "Claude-Export erwartete 1 OUTPUT, erhielt $($final.outputs_copied)." }
    if ($final.statistics.queued_user_messages -ne 1) { throw 'Nachgeschobene HUMAN-Nachricht fehlt im Claude-Export.' }

    $manifestPath = Join-Path $final.archive_path 'ASSETS/ASSET_MANIFEST.json'
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    $manifest.archive_tooling.builder_source = 'CHAT_EXPORTER/BUILDERS/BUILD_CLAUDE_CHAT_EXPORT.ps1'
    $manifest | ConvertTo-Json -Depth 40 | Set-Content -LiteralPath $manifestPath -Encoding UTF8
    $legacy = (& $entry -Mode Verify -ArchivePath $final.archive_path | Out-String) | ConvertFrom-Json
    if ($legacy.result -ne 'PASS') { throw 'Archivprüfung erkennt alte Claude-Builder-Pfade nicht mehr.' }

    Write-Output 'CHAT_EXPORTER claude archive: PASS'
}
finally {
    if (Test-Path -LiteralPath $testRoot) { Remove-Item -LiteralPath $testRoot -Recurse -Force }
}
