[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$exporterSource = Join-Path $PSScriptRoot 'LOCAL_SESSION_EXPORTER.ps1'
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('fragmented-session-exporter-test-' + [guid]::NewGuid().ToString('N'))
$codexRoot = Join-Path $testRoot 'codex'
$sessionRoot = Join-Path $codexRoot 'sessions'
$destination = Join-Path $testRoot 'exports'
$exporter = Join-Path $testRoot 'LOCAL_SESSION_EXPORTER.ps1'
$sessionId = '22222222-2222-2222-2222-222222222222'
$physicalFragmentId = '33333333-3333-3333-3333-333333333333'
$stem = 'X_MAIL_ROUTING_UND_HITL_GPT260910_EXP260916'
$oldCodexHome = $env:CODEX_HOME
$oldThreadId = $env:CODEX_THREAD_ID
$oldSessionId = $env:CODEX_SESSION_ID

try {
    New-Item -ItemType Directory -Path (Join-Path $sessionRoot '2026\09\10') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $sessionRoot '2026\09\12') -Force | Out-Null
    Copy-Item -LiteralPath $exporterSource -Destination $exporter

    $meta1 = '{"timestamp":"2026-09-10T20:00:00Z","type":"session_meta","payload":{"id":"' + $sessionId + '","timestamp":"2026-09-10T20:00:00Z","cwd":"C:\\\\fixture","originator":"test","model_provider":"openai"}}'
    $user = '{"timestamp":"2026-09-10T20:00:01Z","type":"response_item","payload":{"type":"message","id":"u1","role":"user","content":[{"type":"input_text","text":"Route mail"}],"internal_chat_message_metadata_passthrough":{"content_item_kinds":["user.text"]}}}'
    $assistantMainLater = '{"timestamp":"2026-09-12T10:00:05Z","type":"response_item","payload":{"type":"message","id":"a2","role":"assistant","content":[{"type":"output_text","text":"Confirmed"}]}}'
    $meta2 = '{"timestamp":"2026-09-12T10:00:00Z","type":"session_meta","payload":{"id":"' + $sessionId + '","timestamp":"2026-09-12T10:00:00Z","cwd":"C:\\\\fixture","originator":"test","model_provider":"openai"}}'
    $assistant = '{"timestamp":"2026-09-12T10:00:01Z","type":"response_item","payload":{"type":"message","id":"a1","role":"assistant","content":[{"type":"output_text","text":"Routed"}]}}'
    $userReplay = '{"timestamp":"2026-09-12T09:59:59Z","type":"response_item","payload":{"type":"message","id":"u1","role":"user","content":[{"type":"input_text","text":"Route mail"}],"internal_chat_message_metadata_passthrough":{"content_item_kinds":["user.text"]}}}'
    [IO.File]::WriteAllLines((Join-Path $sessionRoot "2026\09\10\rollout-$sessionId.jsonl"), @($meta1, $user, $assistantMainLater), [Text.UTF8Encoding]::new($false))
    # Reale Codex-Fortsetzungen können eine neue physische Rollout-ID im
    # Dateinamen tragen, obwohl session_meta weiterhin die logische Session-ID
    # ausweist. Gerade dieses Fragment muss trotzdem gefunden werden.
    [IO.File]::WriteAllLines((Join-Path $sessionRoot "2026\09\12\rollout-$physicalFragmentId.jsonl"), @($meta2, $assistant, $userReplay), [Text.UTF8Encoding]::new($false))

    $env:CODEX_HOME = $codexRoot
    $env:CODEX_THREAD_ID = $sessionId
    $env:CODEX_SESSION_ID = $sessionId
    & $exporter -Source AKTUELL -Destination $destination -Title $stem | Out-Null

    $output = @(Get-ChildItem -LiteralPath $destination -Directory)
    if ($output.Count -ne 1 -or $output[0].Name -ne $stem) { throw 'Confirmed stem was not used exactly.' }
    $jsonPath = Join-Path $output.FullName ($stem + '__CHAT.json')
    $markdownPath = Join-Path $output.FullName ($stem + '__CHAT.md')
    $rawPath = Join-Path $output.FullName ($stem + '__SOURCE_CODEX.jsonl')
    foreach ($path in @($jsonPath, $markdownPath, $rawPath)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing exact output file: $path" }
    }

    $document = Get-Content -LiteralPath $jsonPath -Raw | ConvertFrom-Json
    if ($document.session.session_id -ne $sessionId) { throw 'Merged session ID mismatch.' }
    if (([DateTimeOffset]$document.session.started_at).ToString('yyyy-MM-dd') -ne '2026-09-10') {
        throw "Earliest session metadata was not retained: $($document.session.started_at)"
    }
    if ($document.integrity.message_count -ne 3) { throw 'Duplicate line was not removed or a message is missing.' }
    if (($document.messages | ForEach-Object source_id) -join ',' -ne 'u1,a1,a2') {
        throw 'Overlapping fragments were not merged into global timestamp order.'
    }
    if ($document.integrity.source_lines -ne 6) { throw 'Merged raw source must retain six provenance records.' }
    if ((Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() -ne $document.integrity.source_sha256) {
        throw 'Merged source hash mismatch.'
    }
    $markdown = Get-Content -LiteralPath $markdownPath -Raw
    if ($markdown -notmatch [regex]::Escape('raw_source: "' + $stem + '__SOURCE_CODEX.jsonl"')) {
        throw 'Markdown raw_source does not use the exact confirmed stem.'
    }
    Write-Output 'LOCAL_SESSION_EXPORTER fragmented-session regression: PASS'
}
finally {
    $env:CODEX_HOME = $oldCodexHome
    $env:CODEX_THREAD_ID = $oldThreadId
    $env:CODEX_SESSION_ID = $oldSessionId
    if (Test-Path -LiteralPath $testRoot) { Remove-Item -LiteralPath $testRoot -Recurse -Force }
}
