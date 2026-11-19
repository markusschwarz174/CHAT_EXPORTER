[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$exporterSource = Join-Path $PSScriptRoot 'LOCAL_SESSION_EXPORTER.ps1'
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('contaminated-session-exporter-test-' + [guid]::NewGuid().ToString('N'))
$codexRoot = Join-Path $testRoot 'codex'
$sessionRoot = Join-Path $codexRoot 'sessions\2026\10\14'
$destination = Join-Path $testRoot 'exports'
$exporter = Join-Path $testRoot 'LOCAL_SESSION_EXPORTER.ps1'
$sessionId = '55555555-5555-5555-5555-555555555555'
$foreignSessionId = '66666666-6666-6666-6666-666666666666'
$physicalFragmentId = '77777777-7777-7777-7777-777777777777'
$oldCodexHome = $env:CODEX_HOME
$oldThreadId = $env:CODEX_THREAD_ID
$oldSessionId = $env:CODEX_SESSION_ID

try {
    [void][IO.Directory]::CreateDirectory($sessionRoot)
    Copy-Item -LiteralPath $exporterSource -Destination $exporter
    $meta = '{"timestamp":"2026-10-14T08:00:00Z","type":"session_meta","payload":{"id":"' + $sessionId + '","timestamp":"2026-10-14T08:00:00Z","cwd":"C:\\\\fixture","originator":"test","model_provider":"openai"}}'
    $user = '{"timestamp":"2026-10-14T08:00:01Z","type":"response_item","payload":{"type":"message","id":"u1","role":"user","content":[{"type":"input_text","text":"Valid message"}],"internal_chat_message_metadata_passthrough":{"content_item_kinds":["user.text"]}}}'
    $foreignMeta = '{"timestamp":"2026-10-14T08:00:02Z","type":"session_meta","payload":{"session_id":"' + $sessionId + '","id":"' + $foreignSessionId + '","thread_source":"guardian_review","parent_thread_id":"' + $sessionId + '","timestamp":"2026-10-14T08:00:02Z","cwd":"C:\\\\foreign","originator":"test","model_provider":"openai"}}'
    $foreignMessage = '{"timestamp":"2026-10-14T08:00:03Z","type":"response_item","payload":{"type":"message","id":"x1","role":"assistant","content":[{"type":"output_text","text":"FOREIGN DATA"}]}}'
    [IO.File]::WriteAllLines((Join-Path $sessionRoot "rollout-$sessionId.jsonl"), @($meta, $user), [Text.UTF8Encoding]::new($false))
    # Das zweite physische Fragment behauptet zuerst, zur Zielsession zu
    # gehoeren, enthaelt danach aber Metadaten und Inhalt einer Fremdsession.
    [IO.File]::WriteAllLines((Join-Path $sessionRoot "rollout-$physicalFragmentId.jsonl"), @($meta, $foreignMeta, $foreignMessage), [Text.UTF8Encoding]::new($false))

    $env:CODEX_HOME = $codexRoot
    $env:CODEX_THREAD_ID = $sessionId
    $env:CODEX_SESSION_ID = $sessionId
    & $exporter -Source AKTUELL -Destination $destination -Title 'Contamination Test' | Out-Null
    $exportDir = @(Get-ChildItem -LiteralPath $destination -Directory)[0]
    $chatPath = @(Get-ChildItem -LiteralPath $exportDir.FullName -File -Filter '*CHAT.json')[0].FullName
    $chat = Get-Content -LiteralPath $chatPath -Raw | ConvertFrom-Json
    if (@($chat.messages).Count -ne 1 -or [string]$chat.messages[0].source_id -ne 'u1') { throw 'Guardian-Review-Fragment wurde nicht sauber aus dem Hauptthread-Export ausgeschlossen.' }
    if ([int]$chat.export.selection.excluded_records -lt 2) { throw 'Ausschluss des Guardian-Fragments wurde nicht als Evidenz erfasst.' }
    Write-Output 'LOCAL_SESSION_EXPORTER guardian-review contamination: PASS'
}
finally {
    $env:CODEX_HOME = $oldCodexHome
    $env:CODEX_THREAD_ID = $oldThreadId
    $env:CODEX_SESSION_ID = $oldSessionId
    if (Test-Path -LiteralPath $testRoot) { Remove-Item -LiteralPath $testRoot -Recurse -Force }
}
