[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$exporterSource = Join-Path $PSScriptRoot 'LOCAL_SESSION_EXPORTER.ps1'
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('local-session-exporter-test-' + [guid]::NewGuid().ToString('N'))
$source = Join-Path $testRoot 'rollout-test-session.jsonl'
$destination = Join-Path $testRoot 'exports'
$exporter = Join-Path $testRoot 'LOCAL_SESSION_EXPORTER.ps1'

try {
    New-Item -ItemType Directory -Path $testRoot | Out-Null
    Copy-Item -LiteralPath $exporterSource -Destination $exporter
    $records = @(
        '{"timestamp":"2026-09-16T10:00:00Z","type":"session_meta","payload":{"session_id":"11111111-1111-1111-1111-111111111111","timestamp":"2026-09-16T10:00:00Z","cwd":"C:\\\\fixture","originator":"test","model_provider":"openai"}}',
        '{"timestamp":"2026-09-16T10:00:01Z","type":"response_item","payload":{"type":"message","id":"u1","role":"user","content":[{"type":"input_text","text":"Export test"}],"internal_chat_message_metadata_passthrough":{"content_item_kinds":["user.text"]}}}',
        '{"timestamp":"2026-09-16T10:00:02Z","type":"response_item","payload":{"type":"message","id":"a1","role":"assistant","content":[{"type":"output_text","text":"Done"}]}}'
    )
    [IO.File]::WriteAllLines($source, $records, [Text.UTF8Encoding]::new($false))

    & $exporter -Source $source -Destination $destination -Title 'Exporter Regression'

    $output = @(Get-ChildItem -LiteralPath $destination -Directory)
    if ($output.Count -ne 1) { throw "Expected one export directory, found $($output.Count)." }

    $jsonPath = Join-Path $output.FullName 'CHAT.json'
    $markdownPath = Join-Path $output.FullName 'CHAT.md'
    $rawPath = Join-Path $output.FullName 'SOURCE_CODEX.jsonl'
    foreach ($path in @($jsonPath, $markdownPath, $rawPath)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Missing export file: $path"
        }
    }

    $document = Get-Content -LiteralPath $jsonPath -Raw | ConvertFrom-Json
    if ($document.integrity.message_count -ne 2) { throw 'Unexpected message count.' }
    if ($document.messages[0].phase -ne $null -or $document.messages[1].phase -ne $null) {
        throw 'Missing phase must normalize to null.'
    }
    if ((Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() -ne $document.integrity.source_sha256) {
        throw 'Source hash mismatch.'
    }

    Write-Output 'LOCAL_SESSION_EXPORTER regression: PASS'
}
finally {
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}
