[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ArchivePath,

    [string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-Sha256Text {
    param([AllowEmptyString()][string]$Text)
    $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ([System.BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $sha.Dispose()
    }
}

function Add-Failure {
    param([string]$Code, [string]$Detail)
    $script:failures.Add([pscustomobject]@{ code = $Code; detail = $Detail })
}

function Test-IsSyntheticUserText {
    param([AllowEmptyString()][string]$Text)
    return $Text -match '(?is)^\s*(?:#\s*AGENTS\.md instructions\b|<external_codex_apps_open_page>|<environment_context>|<app-context>|<skills_instructions>|<permissions instructions>|<tools>|The following is the Codex agent history\b|The following is the Codex agent history added since\b)'
}

function Test-IsApprovalAssistantText {
    param([AllowEmptyString()][string]$Text)
    return $Text -match '(?is)^\s*\{\s*"risk_level"\s*:\s*"(?:low|medium|high)".*"outcome"\s*:\s*"(?:allow|deny|ask)"'
}

function Get-JsonPropertyValue {
    param($Object, [Parameter(Mandatory)][string]$Name)
    if ($null -eq $Object) { return $null }
    $property = $Object.PSObject.Properties[$Name]
    if ($property) { return $property.Value }
    return $null
}

function ConvertTo-UtcDateTimeOffset {
    param([Parameter(Mandatory)]$Value)
    if ($Value -is [DateTimeOffset]) { return $Value.ToUniversalTime() }
    if ($Value -is [DateTime]) { return ([DateTimeOffset]$Value).ToUniversalTime() }
    return [DateTimeOffset]::Parse([string]$Value, [Globalization.CultureInfo]::InvariantCulture).ToUniversalTime()
}

function Get-ExpectedCodexMessages {
    param(
        [Parameter(Mandatory)][string]$RawPath,
        [Parameter(Mandatory)][string]$ThreadId,
        [Parameter(Mandatory)][DateTimeOffset]$Cutoff
    )
    $expected = [Collections.Generic.List[object]]::new()
    $seenMessageIds = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $currentEligible = $false
    foreach ($line in [IO.File]::ReadLines($RawPath)) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $record = $line | ConvertFrom-Json
        if ([string]$record.type -eq 'session_meta') {
            $sessionId = Get-JsonPropertyValue $record.payload 'session_id'
            if (-not $sessionId) { $sessionId = Get-JsonPropertyValue $record.payload 'id' }
            $sourceThreadId = Get-JsonPropertyValue $record.payload 'id'
            if (-not $sourceThreadId) { $sourceThreadId = $sessionId }
            $threadSource = Get-JsonPropertyValue $record.payload 'thread_source'
            if (-not $threadSource) { $threadSource = 'user' }
            $currentEligible = (
                [string]$sessionId -eq $ThreadId -and
                [string]$sourceThreadId -eq $ThreadId -and
                [string]$threadSource -in @('user', 'chatgpt_handoff')
            )
            continue
        }
        if (-not $currentEligible -or [string]$record.type -ne 'response_item' -or [string]$record.payload.type -ne 'message') { continue }
        $role = [string]$record.payload.role
        if ($role -notin @('user', 'assistant')) { continue }
        try { $timestamp = ConvertTo-UtcDateTimeOffset -Value $record.timestamp }
        catch { Add-Failure 'RAW_MESSAGE_TIMESTAMP_INVALID' ([string]$record.payload.id); continue }
        if ($timestamp -gt $Cutoff) { continue }
        if ($role -eq 'user') {
            $metadata = Get-JsonPropertyValue $record.payload 'internal_chat_message_metadata_passthrough'
            $kindsValue = Get-JsonPropertyValue $metadata 'content_item_kinds'
            $kinds = @()
            if ($null -ne $kindsValue) {
                $kinds = @($kindsValue | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            }
            if ($kinds.Count -eq 0) {
                # Spiegelbild der Legacy-Behandlung im Exporter: Aeltere
                # Codex-Rollouts kennzeichnen echte HUMAN-Nachrichten noch
                # nicht mit content_item_kinds. Reine Client-Kontextbloecke
                # bleiben ausgeschlossen; alle anderen Textnachrichten werden
                # deterministisch als user.legacy_text behandelt.
                $legacyTexts = @($record.payload.content | ForEach-Object {
                    $legacyText = Get-JsonPropertyValue $_ 'text'
                    if ($null -ne $legacyText) { [string]$legacyText }
                })
                $legacyContextOnly = (
                    $legacyTexts.Count -gt 0 -and
                    @($legacyTexts | Where-Object {
                        $_ -notmatch '^\s*<(recommended_plugins|environment_context|external_codex_apps_open_page)>'
                    }).Count -eq 0
                )
                if ($legacyContextOnly) { continue }
                $kinds = @('user.legacy_text')
            }
            # Client-seitig eingeblendete Plugin-Empfehlungen sind kein HUMAN-Text.
            # Sie werden wie die anderen Kontextarten von der Archivprüfung ausgeschlossen.
            $unknownKinds = @($kinds | Where-Object { $_ -notmatch '^user\.' -and $_ -notmatch '^(agents_md|environments|additional_content|plugins|skills)\.' })
            if ($unknownKinds.Count -gt 0) {
                Add-Failure 'RAW_USER_CONTENT_KIND_UNKNOWN' ("{0}: {1}" -f $record.payload.id, ($unknownKinds -join ', '))
                continue
            }
            if (@($kinds | Where-Object { $_ -notmatch '^user\.' }).Count -gt 0) { continue }
        }
        $parts = [Collections.Generic.List[string]]::new()
        foreach ($content in @($record.payload.content)) {
            $contentType = [string](Get-JsonPropertyValue $content 'type')
            $allowed = ($role -eq 'user' -and $contentType -eq 'input_text') -or ($role -eq 'assistant' -and $contentType -eq 'output_text')
            if ($allowed) {
                $text = Get-JsonPropertyValue $content 'text'
                if ($null -ne $text) { $parts.Add([string]$text) }
            }
        }
        if ($parts.Count -eq 0) { continue }
        $text = [string]::Join("`n", $parts)
        if ($role -eq 'user' -and (Test-IsSyntheticUserText $text)) { continue }
        if ($role -eq 'assistant' -and (Test-IsApprovalAssistantText $text)) { continue }
        $phase = [string](Get-JsonPropertyValue $record.payload 'phase')
        if ($role -eq 'assistant' -and $phase -and $phase -notin @('commentary', 'final_answer')) { continue }
        $sourceId = [string](Get-JsonPropertyValue $record.payload 'id')
        if (-not $sourceId) { Add-Failure 'RAW_MESSAGE_SOURCE_ID_MISSING' ([string]$record.timestamp); continue }
        if (-not $seenMessageIds.Add($sourceId)) { continue }
        $expected.Add([pscustomobject]@{
            source_id = $sourceId
            timestamp = $timestamp
            role = $role
            content = $text
        })
    }
    # Physische Fortsetzungsfragmente duerfen zeitlich ueberlappen. Der
    # Verifier rekonstruiert dieselbe stabile globale Nachrichtenchronologie
    # wie der Exporter, unabhaengig von der Fragmentreihenfolge im Rohsnapshot.
    return @($expected | Sort-Object -Stable -Property timestamp)
}

$archive = (Resolve-Path -LiteralPath $ArchivePath).Path
if (-not $ReportPath) {
    $ReportPath = Join-Path $archive 'VERIFY_REPORT.json'
}

$chatJsonPath = Join-Path $archive 'CHAT_EXPORT.json'
$chatMarkdownPath = Join-Path $archive 'CHAT_EXPORT.md'
$manifestPath = Join-Path $archive 'ASSETS\ASSET_MANIFEST.json'
$failures = [System.Collections.Generic.List[object]]::new()
$checkedAssets = 0
$chat = $null
$manifest = $null
$rawPath = $null

foreach ($required in @($chatJsonPath, $chatMarkdownPath, $manifestPath)) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) {
        Add-Failure 'REQUIRED_FILE_MISSING' $required
    }
}

if ($failures.Count -eq 0) {
    $chat = Get-Content -LiteralPath $chatJsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json

    $builderSource = [string](Get-JsonPropertyValue $manifest.archive_tooling 'builder_source')
    $isClaudeArchive = (
        $builderSource -in @(
            'CHAT_EXPORTER/BUILDERS/BUILD_CLAUDE_CHAT_EXPORT.ps1'
            'CHAT_EXPORTER/ENGINE/BUILDERS/BUILD_CLAUDE_CHAT_EXPORT.ps1'
        ) -and
        [string]$chat.metadata.model_provider -eq 'anthropic' -and
        [string]$chat.metadata.source_originator -eq 'claude_code'
    )
    $requiresCodexSemantics = -not $isClaudeArchive
    $selection = if ($chat.metadata.PSObject.Properties['selection']) { $chat.metadata.selection } else { $null }
    if ($requiresCodexSemantics -and -not $selection) {
        Add-Failure 'SEMANTIC_SELECTION_METADATA_MISSING' 'metadata.selection fehlt.'
    }
    elseif ($requiresCodexSemantics) {
        if ([string]$selection.policy -ne 'HUMAN_VISIBLE_MAIN_THREAD_V1') { Add-Failure 'SEMANTIC_POLICY_INVALID' ([string]$selection.policy) }
        if (-not [bool]$selection.main_thread_verified) { Add-Failure 'MAIN_THREAD_NOT_VERIFIED' 'main_thread_verified != true' }
        if (-not [bool]$selection.human_visibility_verified) { Add-Failure 'HUMAN_VISIBILITY_NOT_VERIFIED' 'human_visibility_verified != true' }
        if (-not [bool]$selection.chronology_verified) { Add-Failure 'CHRONOLOGY_NOT_VERIFIED' 'chronology_verified != true' }
    }

    foreach ($transcriptFile in @($manifest.transcript.markdown, $manifest.transcript.json)) {
        if (-not $transcriptFile) { continue }
        $transcriptPath = Join-Path $archive ([string]$transcriptFile.stored_path)
        if (-not (Test-Path -LiteralPath $transcriptPath -PathType Leaf)) {
            Add-Failure 'TRANSCRIPT_FILE_MISSING' ([string]$transcriptFile.stored_path)
            continue
        }
        $transcriptItem = Get-Item -LiteralPath $transcriptPath
        if ([int64]$transcriptFile.size_bytes -ne $transcriptItem.Length) {
            Add-Failure 'TRANSCRIPT_SIZE_MISMATCH' ([string]$transcriptFile.stored_path)
        }
        $actualTranscriptHash = (Get-FileHash -LiteralPath $transcriptPath -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actualTranscriptHash -ne [string]$transcriptFile.sha256) {
            Add-Failure 'TRANSCRIPT_HASH_MISMATCH' ([string]$transcriptFile.stored_path)
        }
    }

    if ($requiresCodexSemantics -and (-not $manifest.PSObject.Properties['source_raw'] -or [string]$manifest.source_raw.status -ne 'COPIED')) {
        Add-Failure 'SEMANTIC_EVIDENCE_MISSING' 'Codex-Archiv verlangt source_raw.status=COPIED.'
    }
    elseif ($manifest.PSObject.Properties['source_raw'] -and [string]$manifest.source_raw.status -eq 'COPIED') {
        $rawPath = Join-Path $archive ([string]$manifest.source_raw.stored_path)
        if (-not (Test-Path -LiteralPath $rawPath -PathType Leaf)) {
            Add-Failure 'RAW_SOURCE_MISSING' ([string]$manifest.source_raw.stored_path)
        }
        else {
            $rawItem = Get-Item -LiteralPath $rawPath
            if ([int64]$manifest.source_raw.size_bytes -ne $rawItem.Length) { Add-Failure 'RAW_SOURCE_SIZE_MISMATCH' ([string]$manifest.source_raw.stored_path) }
            $actualRawHash = (Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($actualRawHash -ne [string]$manifest.source_raw.sha256) { Add-Failure 'RAW_SOURCE_HASH_MISMATCH' ([string]$manifest.source_raw.stored_path) }
        }
    }

    $fingerprintParts = [System.Collections.Generic.List[string]]::new()
    $expectedSequence = 1
    $previousTimestamp = $null
    $cutoff = $null
    if ($requiresCodexSemantics -and $selection -and $selection.cutoff_at_utc) {
        try { $cutoff = ConvertTo-UtcDateTimeOffset -Value $selection.cutoff_at_utc }
        catch { Add-Failure 'CUTOFF_INVALID' ([string]$selection.cutoff_at_utc) }
    }
    elseif ($requiresCodexSemantics -and $selection) {
        Add-Failure 'CUTOFF_MISSING' 'selection.cutoff_at_utc fehlt.'
    }
    $cutoffSourceId = if ($selection -and $selection.PSObject.Properties['cutoff_source_id']) { [string]$selection.cutoff_source_id } else { $null }
    if ($requiresCodexSemantics -and -not $cutoffSourceId) {
        Add-Failure 'CUTOFF_SOURCE_ID_MISSING' 'selection.cutoff_source_id fehlt.'
    }
    foreach ($message in $chat.messages) {
        if ($requiresCodexSemantics) {
        if ([int]$message.sequence -ne $expectedSequence) {
            Add-Failure 'MESSAGE_SEQUENCE_INVALID' ("expected={0}; actual={1}" -f $expectedSequence, $message.sequence)
        }
        $expectedSequence++
        if ([string]$message.role -notin @('user', 'assistant')) {
            Add-Failure 'ROLE_NOT_HUMAN_VISIBLE' ("sequence={0}; role={1}" -f $message.sequence, $message.role)
        }
        if ([string]$message.role -eq 'assistant' -and [string]$message.phase -notin @('commentary', 'final_answer')) {
            Add-Failure 'ASSISTANT_PHASE_NOT_HUMAN_VISIBLE' ("sequence={0}; phase={1}" -f $message.sequence, $message.phase)
        }
        if ([string]$message.role -eq 'user' -and (Test-IsSyntheticUserText -Text ([string]$message.content))) {
            Add-Failure 'SYNTHETIC_CONTEXT_EXPORTED' ("sequence={0}" -f $message.sequence)
        }
        if ([string]$message.role -eq 'assistant' -and (Test-IsApprovalAssistantText -Text ([string]$message.content))) {
            Add-Failure 'APPROVAL_REVIEW_EXPORTED' ("sequence={0}" -f $message.sequence)
        }
        $messageTimestamp = $null
        try { $messageTimestamp = ConvertTo-UtcDateTimeOffset -Value $message.timestamp_utc }
        catch { Add-Failure 'MESSAGE_TIMESTAMP_INVALID' ("sequence={0}" -f $message.sequence) }
        if ($messageTimestamp) {
            if ($previousTimestamp -and $messageTimestamp -lt $previousTimestamp) {
                Add-Failure 'MESSAGE_CHRONOLOGY_REGRESSION' ("sequence={0}" -f $message.sequence)
            }
            if ($cutoff -and $messageTimestamp -gt $cutoff) {
                Add-Failure 'MESSAGE_AFTER_CUTOFF' ("sequence={0}" -f $message.sequence)
            }
            $previousTimestamp = $messageTimestamp
        }
        $provenance = if ($message.PSObject.Properties['provenance']) { $message.provenance } else { $null }
        if (-not $provenance) {
            Add-Failure 'MESSAGE_PROVENANCE_MISSING' ("sequence={0}" -f $message.sequence)
        }
        else {
            if ([string]$provenance.source_session_id -ne [string]$chat.metadata.thread_id) {
                Add-Failure 'MESSAGE_THREAD_MISMATCH' ("sequence={0}" -f $message.sequence)
            }
            if (
                [string]$provenance.source_thread_id -ne [string]$chat.metadata.thread_id -or
                [string]$provenance.source_thread_source -notin @('user', 'chatgpt_handoff')
            ) {
                Add-Failure 'MESSAGE_MAIN_THREAD_INVALID' ("sequence={0}" -f $message.sequence)
            }
            if ([string]$provenance.record_type -ne 'response_item' -or [string]$provenance.payload_type -ne 'message' -or [string]$provenance.visibility -ne 'HUMAN_VISIBLE') {
                Add-Failure 'MESSAGE_PROVENANCE_INVALID' ("sequence={0}" -f $message.sequence)
            }
            $expectedContentType = if ([string]$message.role -eq 'user') { 'input_text' } else { 'output_text' }
            if (@($provenance.content_types | Where-Object { $_ -ne $expectedContentType }).Count -gt 0 -or @($provenance.content_types).Count -eq 0) {
                Add-Failure 'MESSAGE_CONTENT_TYPE_INVALID' ("sequence={0}" -f $message.sequence)
            }
            $provenanceKinds = @((Get-JsonPropertyValue $provenance 'content_item_kinds') | ForEach-Object { [string]$_ })
            if ([string]$message.role -eq 'user' -and ($provenanceKinds.Count -eq 0 -or @($provenanceKinds | Where-Object { $_ -notmatch '^user\.' }).Count -gt 0)) {
                Add-Failure 'MESSAGE_CONTENT_ITEM_KIND_INVALID' ("sequence={0}" -f $message.sequence)
            }
        }
        }
        $actualMessageHash = Get-Sha256Text -Text ([string]$message.content)
        if ($actualMessageHash -ne [string]$message.content_sha256) {
            Add-Failure 'MESSAGE_HASH_MISMATCH' ("sequence={0}" -f $message.sequence)
        }
        $fingerprintParts.Add(([string]$message.role + [char]0 + [string]$message.content))
    }

    $fingerprintInput = [string]::Join([char]1, $fingerprintParts)
    $actualFingerprint = Get-Sha256Text -Text $fingerprintInput
    $expectedFingerprint = [string]$chat.metadata.integrity.transcript_fingerprint
    if ($actualFingerprint -ne $expectedFingerprint) {
        Add-Failure 'TRANSCRIPT_FINGERPRINT_MISMATCH' ("expected={0}; actual={1}" -f $expectedFingerprint, $actualFingerprint)
    }

    if ($chat.metadata.PSObject.Properties['statistics']) {
        if ([int]$chat.metadata.statistics.messages_total -ne @($chat.messages).Count) {
            Add-Failure 'MESSAGE_COUNT_MISMATCH' 'metadata.statistics.messages_total stimmt nicht.'
        }
    }

    if ($requiresCodexSemantics -and $rawPath -and (Test-Path -LiteralPath $rawPath -PathType Leaf) -and $cutoff) {
        $expectedMessages = @(Get-ExpectedCodexMessages -RawPath $rawPath -ThreadId ([string]$chat.metadata.thread_id) -Cutoff $cutoff)
        if ($expectedMessages.Count -ne @($chat.messages).Count) {
            Add-Failure 'SEMANTIC_MESSAGE_COUNT_MISMATCH' ("expected={0}; actual={1}" -f $expectedMessages.Count, @($chat.messages).Count)
        }
        $compareCount = [Math]::Min($expectedMessages.Count, @($chat.messages).Count)
        for ($index = 0; $index -lt $compareCount; $index++) {
            $expectedMessage = $expectedMessages[$index]
            $actualMessage = @($chat.messages)[$index]
            if ([string]$actualMessage.source_id -ne [string]$expectedMessage.source_id -or
                [string]$actualMessage.role -ne [string]$expectedMessage.role -or
                [string]$actualMessage.content -ne [string]$expectedMessage.content) {
                Add-Failure 'SEMANTIC_MESSAGE_SELECTION_MISMATCH' ("sequence={0}; expected_source_id={1}; actual_source_id={2}" -f ($index + 1), $expectedMessage.source_id, $actualMessage.source_id)
            }
        }
        $cutoffMatches = @($chat.messages | Where-Object source_id -eq $cutoffSourceId)
        if ($cutoffMatches.Count -ne 1 -or [string]$cutoffMatches[0].role -ne 'user') {
            Add-Failure 'CUTOFF_SOURCE_ID_INVALID' ([string]$cutoffSourceId)
        }
        else {
            try { $cutoffMessageTime = ConvertTo-UtcDateTimeOffset -Value $cutoffMatches[0].timestamp_utc }
            catch { $cutoffMessageTime = $null }
            if (-not $cutoffMessageTime -or $cutoffMessageTime -ne $cutoff) {
                Add-Failure 'CUTOFF_BINDING_MISMATCH' ([string]$cutoffSourceId)
            }
        }
    }

    $assetRecords = @()
    if ($manifest.inputs) {
        $assetRecords += @($manifest.inputs)
    }
    foreach ($snapshot in @($manifest.outputs.repository_snapshots)) {
        foreach ($file in @($snapshot.files)) {
            $assetRecords += $file
        }
    }
    if ($manifest.outputs.files) {
        $assetRecords += @($manifest.outputs.files)
    }

    foreach ($asset in $assetRecords) {
        if ([string]$asset.status -eq 'MISSING') {
            Add-Failure 'REQUIRED_ASSET_MISSING' ([string]$asset.original_path)
            continue
        }
        if ([string]$asset.status -ne 'COPIED') {
            continue
        }

        $assetPath = Join-Path $archive ([string]$asset.stored_path)
        if (-not (Test-Path -LiteralPath $assetPath -PathType Leaf)) {
            Add-Failure 'COPIED_ASSET_NOT_FOUND' ([string]$asset.stored_path)
            continue
        }

        $file = Get-Item -LiteralPath $assetPath
        if ([int64]$asset.size_bytes -ne $file.Length) {
            Add-Failure 'ASSET_SIZE_MISMATCH' ([string]$asset.stored_path)
        }

        $actualAssetHash = (Get-FileHash -LiteralPath $assetPath -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actualAssetHash -ne [string]$asset.sha256) {
            Add-Failure 'ASSET_HASH_MISMATCH' ([string]$asset.stored_path)
        }
        $checkedAssets++
    }
}

$report = [ordered]@{
    schema_version = '1.1.0'
    checked_at_utc = [DateTime]::UtcNow.ToString('o')
    archive_path = $archive
    result = if ($failures.Count -eq 0) { 'PASS' } else { 'FAIL' }
    messages_checked = if ($chat) { @($chat.messages).Count } else { 0 }
    copied_assets_checked = $checkedAssets
    failures = @($failures)
}

$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding UTF8
$report | ConvertTo-Json -Depth 8

if ($failures.Count -gt 0) {
    throw "EXPORT_GATE_FAIL: $($failures.Count) Validierungsfehler. Bericht: $ReportPath"
}
