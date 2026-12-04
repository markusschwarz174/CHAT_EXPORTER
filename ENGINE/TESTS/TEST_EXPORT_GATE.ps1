[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('chat-export-gate-test-' + [guid]::NewGuid().ToString('N'))
$codexRoot = Join-Path $testRoot 'codex'
$sessionRoot = Join-Path $codexRoot 'sessions\2026\10\14'
$destination = Join-Path $testRoot 'exports'
$sessionId = '44444444-4444-4444-4444-444444444444'
$oldCodexHome = $env:CODEX_HOME
$oldThreadId = $env:CODEX_THREAD_ID
$oldSessionId = $env:CODEX_SESSION_ID
$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$entryPoint = Join-Path $projectRoot 'CHAT_EXPORTER.ps1'

try {
    [void][IO.Directory]::CreateDirectory($sessionRoot)
    $records = @(
        ('{"timestamp":"2026-10-14T08:00:00Z","type":"session_meta","payload":{"id":"' + $sessionId + '","timestamp":"2026-10-14T08:00:00Z","cwd":"C:\\\\fixture","originator":"test","model_provider":"openai"}}'),
        '{"timestamp":"2026-10-14T08:00:00.500Z","type":"response_item","payload":{"type":"message","id":"skill-context","role":"user","content":[{"type":"input_text","text":"Internal selected skill instructions"}],"internal_chat_message_metadata_passthrough":{"content_item_kinds":["skills.selected_skill_instructions"]}}}',
        '{"timestamp":"2026-10-14T08:00:01.547Z","type":"response_item","payload":{"type":"message","id":"u1","role":"user","content":[{"type":"input_text","text":"Export gate test"}],"internal_chat_message_metadata_passthrough":{"content_item_kinds":["user.text"]}}}',
        '{"timestamp":"2026-10-14T08:00:02.600Z","type":"response_item","payload":{"type":"message","id":"a1","role":"assistant","phase":"final_answer","content":[{"type":"output_text","text":"Done"}]}}',
        '{"timestamp":"2026-10-14T08:00:03Z","type":"response_item","payload":{"type":"message","id":"approval-user","role":"user","content":[{"type":"input_text","text":"The following is the Codex agent history whose request action you are assessing."}],"internal_chat_message_metadata_passthrough":{"content_item_kinds":["user.text"]}}}',
        '{"timestamp":"2026-10-14T08:00:04Z","type":"response_item","payload":{"type":"message","id":"approval-assistant","role":"assistant","phase":"final_answer","content":[{"type":"output_text","text":"{\"risk_level\":\"low\",\"outcome\":\"allow\"}"}]}}'
    )
    [IO.File]::WriteAllLines((Join-Path $sessionRoot "rollout-$sessionId.jsonl"), $records, [Text.UTF8Encoding]::new($false))
    $env:CODEX_HOME = $codexRoot
    $env:CODEX_THREAD_ID = $sessionId
    $env:CODEX_SESSION_ID = $sessionId

    foreach ($mode in @('Preflight', 'CodexArchive', 'CodexRaw', 'CodexOrchestratedArchive', 'ClaudeArchive')) {
        $route = & $entryPoint -Mode $mode | ConvertFrom-Json
        if ($route.gate -ne 'PREFLIGHT' -or $route.trigger -ne 'PREFLIGHT CHAT EXPORTER') {
            throw "Direkter Modus $mode hat PREFLIGHT umgangen."
        }
    }
    $defaultRoute = & $entryPoint | ConvertFrom-Json
    if ($defaultRoute.gate -ne 'PREFLIGHT') { throw 'Aufruf ohne Modus hat PREFLIGHT umgangen.' }
    foreach ($invalid in @('OK', 'OK EXPORTED', 'OK – Zielordner: relative')) {
        try {
            & $entryPoint -Mode Preflight -ExportMode CodexArchive -Approval $invalid
            throw "Ungueltige Freigabe akzeptiert: $invalid"
        } catch {
            if ($_.Exception.Message -notlike 'PREFLIGHT_APPROVAL_REQUIRED:*') { throw }
        }
    }
    try {
        & $entryPoint -Mode Preflight -ExportMode CodexArchive -Approval "OK – Zielordner: $destination" -Destination "$destination-other"
        throw 'Zielueberschreibung wurde akzeptiert.'
    } catch {
        if ($_.Exception.Message -notlike 'PREFLIGHT_APPROVAL_REQUIRED:*') { throw }
    }
    foreach ($provider in @('CODEX', 'CLAUDE')) {
        try {
            & (Join-Path $projectRoot "ENGINE\BUILDERS\BUILD_${provider}_CHAT_EXPORT.ps1") -DryRun
            throw "Direkter Aufruf des Builders $provider wurde akzeptiert."
        } catch {
            if ($_.Exception.Message -notlike 'PREFLIGHT_REQUIRED:*') { throw }
        }
    }
    if (Test-Path -LiteralPath $destination) { throw 'PREFLIGHT-Route schrieb bereits ins Ziel.' }

    $preview = (& $entryPoint -Mode Preflight -ExportMode CodexArchive -Approval "OK – Zielordner: $destination" -Source AKTUELL -DryRun | Out-String) | ConvertFrom-Json
    if ($preview.gate -ne 'PRECHECK' -or $preview.result -ne 'READY') { throw 'PRECHECK lieferte keinen READY-Status.' }
    if ($preview.thread_id -ne $sessionId) { throw 'PRECHECK lieferte eine falsche Chat-ID.' }
    if (-not $preview.proposed_sidebar_name_after_pass.StartsWith('X_')) { throw 'PRECHECK lieferte keinen Namensentwurf.' }
    $previewCutoff = ([DateTimeOffset]$preview.suggested_cutoff_at_utc).ToUniversalTime().ToString('o')
    if ($previewCutoff -ne '2026-10-14T08:00:01.5470000+00:00') { throw 'PRECHECK verlor die Subsekundenpraezision des HUMAN-Cutoffs.' }

    $result = (& $entryPoint -Mode Preflight -ExportMode CodexArchive -Approval "OK – Zielordner: $destination" -Source AKTUELL -Title 'Gate Smoke Test' -CutoffTimestampUtc $previewCutoff -CutoffSourceId ([string]$preview.suggested_cutoff_source_id) | Out-String) | ConvertFrom-Json
    if ($result.gate -ne 'FINAL' -or $result.result -ne 'PASS') { throw 'Automatisches Export-Gate lieferte keinen PASS.' }
    if ([int]$result.message_count -ne 1) { throw 'Semantik-Gate hielt den gebundenen HUMAN-Cutoff nicht ein.' }
    if ($result.thread_id -ne $sessionId) { throw 'FINAL lieferte eine falsche Chat-ID.' }
    if ($result.input_bytes -ne 0 -or $result.output_bytes -ne 0) { throw 'Export ohne Assets lieferte falsche Byte-Zahlen.' }
    if (-not $result.proposed_sidebar_name.StartsWith('X_GATE_SMOKE_TEST_GPT261014_EXP')) { throw 'PASS lieferte keinen kopierbaren Namensvorschlag.' }
    $archivePath = [string]$result.archive_path

    $chatPath = Join-Path $archivePath 'CHAT_EXPORT.json'
    $manifestPath = Join-Path $archivePath 'ASSETS\ASSET_MANIFEST.json'
    $chat = Get-Content -LiteralPath $chatPath -Raw | ConvertFrom-Json
    $chat.metadata.PSObject.Properties.Remove('selection')
    $chat.metadata.model_provider = 'anthropic'
    $chat | ConvertTo-Json -Depth 40 | Set-Content -LiteralPath $chatPath -Encoding UTF8
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    $manifest.PSObject.Properties.Remove('source_raw')
    $manifest.transcript.json.size_bytes = (Get-Item $chatPath).Length
    $manifest.transcript.json.sha256 = (Get-FileHash $chatPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $manifest | ConvertTo-Json -Depth 40 | Set-Content -LiteralPath $manifestPath -Encoding UTF8
    $null = & pwsh -NoProfile -File (Join-Path $archivePath 'VERIFY_CHAT_ARCHIVE.ps1') -ArchivePath $archivePath 2>&1
    if ($LASTEXITCODE -eq 0) { throw 'Fehlende Semantik-Metadaten wurden nicht blockiert.' }
    $semanticReport = Get-Content -LiteralPath (Join-Path $archivePath 'VERIFY_REPORT.json') -Raw | ConvertFrom-Json
    if ('SEMANTIC_SELECTION_METADATA_MISSING' -notin @($semanticReport.failures.code)) { throw 'Semantik-Gate meldete nicht den erwarteten Fehlercode.' }
    if ('SEMANTIC_EVIDENCE_MISSING' -notin @($semanticReport.failures.code)) { throw 'Fehlende Codex-Rohquelle oder Provider-Umetikettierung wurde nicht blockiert.' }

    Add-Content -LiteralPath (Join-Path $archivePath 'CHAT_EXPORT.md') -Value 'CORRUPTION'
    $null = & pwsh -NoProfile -File (Join-Path $archivePath 'VERIFY_CHAT_ARCHIVE.ps1') -ArchivePath $archivePath 2>&1
    if ($LASTEXITCODE -eq 0) { throw 'Korruption wurde nicht durch das Gate blockiert.' }
    $failedReport = Get-Content -LiteralPath (Join-Path $archivePath 'VERIFY_REPORT.json') -Raw | ConvertFrom-Json
    if ($failedReport.result -ne 'FAIL') { throw 'Fehlgeschlagene Verifikation schrieb keinen FAIL-Report.' }

    $retry = (& $entryPoint -Mode Preflight -ExportMode CodexArchive -Approval "OK – Zielordner: $destination" -Source AKTUELL -Title 'Gate Smoke Test' -CutoffTimestampUtc $previewCutoff -CutoffSourceId ([string]$preview.suggested_cutoff_source_id) | Out-String) | ConvertFrom-Json
    if ($retry.result -ne 'PASS' -or $retry.archive_path -eq $archivePath) {
        throw 'Neustart nach FAIL erzeugte kein neues PASS-Archiv.'
    }
    $previousReport = Get-Content -LiteralPath $result.verification_report -Raw | ConvertFrom-Json
    if ($previousReport.result -ne 'FAIL') { throw 'Neustart hat das vorherige FAIL-Archiv überschrieben.' }
    Write-Output 'CHAT_EXPORTER gate smoke test: PASS'
}
finally {
    $env:CODEX_HOME = $oldCodexHome
    $env:CODEX_THREAD_ID = $oldThreadId
    $env:CODEX_SESSION_ID = $oldSessionId
    if (Test-Path -LiteralPath $testRoot) { Remove-Item -LiteralPath $testRoot -Recurse -Force }
}
