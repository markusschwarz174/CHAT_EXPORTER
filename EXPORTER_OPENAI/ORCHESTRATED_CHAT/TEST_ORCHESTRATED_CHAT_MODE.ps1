[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$entryPoint = Join-Path $projectRoot 'CHAT_EXPORTER.ps1'
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('orchestrated-chat-exporter-test-' + [guid]::NewGuid().ToString('N'))
$sessionRoot = Join-Path $testRoot 'codex\sessions\2026\11\24'
$destination = Join-Path $testRoot 'exports'
$sessionId = '88888888-8888-8888-8888-888888888888'
$sourceThreadId = '99999999-9999-9999-9999-999999999999'
$oldCodexHome = $env:CODEX_HOME
$oldThreadId = $env:CODEX_THREAD_ID
$oldSessionId = $env:CODEX_SESSION_ID

try {
    [void][IO.Directory]::CreateDirectory($sessionRoot)
    $records = @(
        ('{"timestamp":"2026-11-24T08:00:00Z","type":"session_meta","payload":{"session_id":"' + $sessionId + '","id":"' + $sessionId + '","thread_source":"agent_created_thread","timestamp":"2026-11-24T08:00:00Z","cwd":"C:\\\\fixture","originator":"codex","model_provider":"openai"}}'),
        '{"timestamp":"2026-11-24T08:00:00.100Z","type":"response_item","payload":{"type":"message","id":"context","role":"user","content":[{"type":"input_text","text":"# AGENTS.md instructions for fixture"}],"internal_chat_message_metadata_passthrough":{"content_item_kinds":["agents_md.instructions"]}}}',
        ('{"timestamp":"2026-11-24T08:00:01Z","type":"response_item","payload":{"type":"function_call_output","id":"d1","name":"create_thread","namespace":"codex_app","output":"<codex_delegation>\n  <source_thread_id>' + $sourceThreadId + '</source_thread_id>\n  <input>Pruefe Band 1 vollstaendig.</input>\n</codex_delegation>"}}'),
        '{"timestamp":"2026-11-24T08:00:02Z","type":"response_item","payload":{"type":"message","id":"a1","role":"assistant","phase":"commentary","content":[{"type":"output_text","text":"Ich pruefe Band 1."}]}}',
        '{"timestamp":"2026-11-24T08:00:03Z","type":"response_item","payload":{"type":"message","id":"a2","role":"assistant","phase":"final_answer","content":[{"type":"output_text","text":"Band 1 ist geprueft."}]}}',
        ('{"timestamp":"2026-11-24T08:00:04Z","type":"response_item","payload":{"type":"function_call_output","id":"d2","name":"send_message_to_thread","namespace":"codex_app","output":"<codex_delegation>\n  <source_thread_id>' + $sourceThreadId + '</source_thread_id>\n  <input>EXPORTIERE den Chat.</input>\n</codex_delegation>"}}'),
        '{"timestamp":"2026-11-24T08:00:05Z","type":"response_item","payload":{"type":"message","id":"a3","role":"assistant","phase":"commentary","content":[{"type":"output_text","text":"Diese Exportarbeit liegt nach dem Cutoff."}]}}'
    )
    [IO.File]::WriteAllLines((Join-Path $sessionRoot "rollout-$sessionId.jsonl"), $records, [Text.UTF8Encoding]::new($false))

    $env:CODEX_HOME = Join-Path $testRoot 'codex'
    $env:CODEX_THREAD_ID = $sessionId
    $env:CODEX_SESSION_ID = $sessionId

    $directFailed = $false
    try {
        $null = & $entryPoint -Mode Preflight -ExportMode CodexArchive -Approval "OK – Zielordner: $destination" -Source AKTUELL -Title 'Direct Must Reject' -DryRun 2>&1
    }
    catch { $directFailed = $true }
    if (-not $directFailed) { throw 'Der direkte Codex-Modus akzeptierte unerlaubt einen agent_created_thread.' }

    $preview = (& $entryPoint -Mode Preflight -ExportMode CodexOrchestratedArchive -Approval "OK – Zielordner: $destination" -Source AKTUELL -Title 'Orchestrated Chat Test' -DryRun | Out-String) | ConvertFrom-Json
    if ($preview.gate -ne 'PRECHECK' -or $preview.result -ne 'READY') { throw 'Orchestrierter PRECHECK war nicht READY.' }
    if ($preview.suggested_cutoff_source_id -ne 'd2' -or $preview.suggested_cutoff_role -ne 'orchestrator') { throw 'Orchestrierter Cutoff wurde nicht an die letzte Delegation gebunden.' }

    $final = (& $entryPoint -Mode Preflight -ExportMode CodexOrchestratedArchive -Approval "OK – Zielordner: $destination" -Source AKTUELL -Title 'Orchestrated Chat Test' -CutoffTimestampUtc ([string]$preview.suggested_cutoff_at_utc) -CutoffSourceId ([string]$preview.suggested_cutoff_source_id) | Out-String) | ConvertFrom-Json
    if ($final.gate -ne 'FINAL' -or $final.result -ne 'PASS') { throw 'Orchestrierter Export lieferte keinen FINAL/PASS.' }

    $chat = Get-Content -LiteralPath (Join-Path $final.archive_path 'CHAT_EXPORT.json') -Raw | ConvertFrom-Json
    if ([string]$chat.metadata.selection.policy -ne 'ORCHESTRATED_WORK_CHAT_V1') { throw 'Falsche Auswahlpolitik im orchestrierten Archiv.' }
    if ((@($chat.messages | ForEach-Object role) -join ',') -ne 'orchestrator,assistant,assistant,orchestrator') { throw 'Delegations- und Assistant-Rollen wurden nicht korrekt rekonstruiert.' }
    if ([string]$chat.messages[0].provenance.orchestrator_thread_id -ne $sourceThreadId) { throw 'Quell-Thread-ID der Delegation fehlt.' }
    if ([string]$chat.messages[3].content -ne 'EXPORTIERE den Chat.') { throw 'Delegationstext wurde veraendert.' }

    Write-Output 'CHAT_EXPORTER orchestrated-chat mode: PASS'
}
finally {
    $env:CODEX_HOME = $oldCodexHome
    $env:CODEX_THREAD_ID = $oldThreadId
    $env:CODEX_SESSION_ID = $oldSessionId
    if (Test-Path -LiteralPath $testRoot) { Remove-Item -LiteralPath $testRoot -Recurse -Force }
}
