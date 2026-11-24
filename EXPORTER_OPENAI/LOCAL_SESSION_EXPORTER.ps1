[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$Source,

    [Parameter(Position = 1)]
    [string]$Destination,

    [string]$Title,

    [string]$CutoffTimestampUtc,

    [string]$CutoffSourceId,

    [ValidateSet('Direct', 'Orchestrated')]
    [string]$ConversationMode = 'Direct',

    [switch]$IncludeInternal
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:ExporterName = 'LOCAL_SESSION_EXPORTER'
$script:ExporterVersion = '1.3.0'
$script:SchemaVersion = '1.2.0'
$script:Utf8NoBom = [System.Text.UTF8Encoding]::new($false)

$orchestratedModePath = Join-Path $PSScriptRoot 'ORCHESTRATED_CHAT\ORCHESTRATED_CHAT_MODE.ps1'
if ($ConversationMode -eq 'Orchestrated') {
    if (-not (Test-Path -LiteralPath $orchestratedModePath -PathType Leaf)) {
        throw "Orchestrierter Codex-Modus fehlt: $orchestratedModePath"
    }
    . $orchestratedModePath
    $conversationDefinition = Get-OrchestratedChatModeDefinition
}
else {
    $conversationDefinition = [pscustomobject]@{
        Policy = 'HUMAN_VISIBLE_MAIN_THREAD_V1'
        ThreadSources = @('user', 'chatgpt_handoff')
        DelegationTools = @()
        AllowedRoles = @('user', 'assistant')
        CutoffRoles = @('user')
    }
}

function Get-CodexHome {
    if ($env:CODEX_HOME) {
        return [IO.Path]::GetFullPath($env:CODEX_HOME)
    }
    $profilePath = [Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
    return Join-Path $profilePath '.codex'
}

function Get-SessionSourceDescriptor {
    param([Parameter(Mandatory)][string]$Path)

    $shareMode = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
    $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, $shareMode)
    try {
        $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::UTF8, $true, 4096, $true)
        try {
            while (-not $reader.EndOfStream) {
                $line = $reader.ReadLine()
                if ([string]::IsNullOrWhiteSpace($line)) { continue }
                $record = $line | ConvertFrom-Json
                if ($record.type -ne 'session_meta') { continue }
                $payloadSessionId = $record.payload.PSObject.Properties['session_id']
                $payloadId = $record.payload.PSObject.Properties['id']
                $sessionId = if ($payloadSessionId) { [string]$payloadSessionId.Value } elseif ($payloadId) { [string]$payloadId.Value } else { $null }
                if (-not $sessionId) { throw "Session-Metadaten ohne Session-ID in '$Path'." }
                $payloadTimestamp = $record.payload.PSObject.Properties['timestamp']
                $timestampValue = if ($payloadTimestamp) { $payloadTimestamp.Value } else { $record.timestamp }
                $startedAt = [DateTimeOffset]::Parse((ConvertTo-IsoTimestamp -Value $timestampValue))
                return [pscustomobject]@{ Path = $Path; SessionId = $sessionId; StartedAt = $startedAt }
            }
        }
        finally { $reader.Dispose() }
    }
    finally { $stream.Dispose() }
    throw "Die JSONL-Datei enthält keinen session_meta-Datensatz: '$Path'."
}

function Resolve-SessionSources {
    param([Parameter(Mandatory)][string]$Selection)

    $selectionValue = $Selection.Trim().Trim('"')
    if (Test-Path -LiteralPath $selectionValue -PathType Leaf) {
        return ,(Get-SessionSourceDescriptor -Path (Resolve-Path -LiteralPath $selectionValue).Path)
    }

    $sessionId = $selectionValue
    if ($selectionValue -match '^(?i:aktuell|current|diese|this)$') {
        $sessionId = if ($env:CODEX_SESSION_ID) { $env:CODEX_SESSION_ID } else { $env:CODEX_THREAD_ID }
        if (-not $sessionId) {
            throw 'Die aktuelle Session-ID ist nicht in CODEX_SESSION_ID oder CODEX_THREAD_ID verfügbar. Übergib stattdessen die Session-ID oder den vollständigen JSONL-Pfad.'
        }
    }

    if ($sessionId -notmatch '^[0-9a-fA-F-]{32,36}$') {
        throw "Ungültige Auswahl '$Selection'. Erlaubt sind AKTUELL, eine Session-ID oder ein vollständiger JSONL-Pfad."
    }

    $codexHome = Get-CodexHome
    $searchRoots = @(
        (Join-Path $codexHome 'sessions'),
        (Join-Path $codexHome 'archived_sessions')
    )
    $descriptors = [Collections.Generic.List[object]]::new()
    foreach ($root in $searchRoots) {
        if (Test-Path -LiteralPath $root -PathType Container) {
            foreach ($candidate in Get-ChildItem -LiteralPath $root -File -Recurse -Filter 'rollout-*.jsonl' -ErrorAction SilentlyContinue) {
                try {
                    $descriptor = Get-SessionSourceDescriptor -Path $candidate.FullName
                    if ($descriptor.SessionId -eq $sessionId) {
                        $descriptors.Add($descriptor)
                    }
                }
                catch {
                    # Eine unlesbare, nicht eindeutig zuordenbare Fremd-Session darf
                    # die Suche nach der angefragten Session nicht abbrechen.
                }
            }
        }
    }
    if ($descriptors.Count -eq 0) {
        throw "Keine lokale Transkriptdatei für Session '$sessionId' gefunden."
    }
    return @($descriptors | Sort-Object StartedAt, Path)
}

function ConvertTo-NormalizedToken {
    param(
        [Parameter(Mandatory)][string]$Value,
        [int]$MaximumLength = 110
    )

    $token = $Value
    $token = $token.Replace('Ä', 'AE').Replace('Ö', 'OE').Replace('Ü', 'UE')
    $token = $token.Replace('ä', 'AE').Replace('ö', 'OE').Replace('ü', 'UE').Replace('ß', 'SS')
    $token = $token.Normalize([Text.NormalizationForm]::FormD)
    $builder = [Text.StringBuilder]::new()
    foreach ($character in $token.ToCharArray()) {
        $category = [Globalization.CharUnicodeInfo]::GetUnicodeCategory($character)
        if ($category -ne [Globalization.UnicodeCategory]::NonSpacingMark) {
            [void]$builder.Append($character)
        }
    }
    $token = $builder.ToString().Normalize([Text.NormalizationForm]::FormC).ToUpperInvariant()
    $token = [regex]::Replace($token, '[^A-Z0-9]+', '_')
    $token = [regex]::Replace($token, '_{2,}', '_').Trim('_')
    if (-not $token) { $token = 'UNTITLED_CHAT' }
    if ($token.Length -gt $MaximumLength) {
        $token = $token.Substring(0, $MaximumLength).TrimEnd('_')
    }
    return $token
}

function Get-TextFromContent {
    param($Content)

    if ($null -eq $Content) { return $null }
    foreach ($propertyName in @('text', 'content', 'say')) {
        $property = $Content.PSObject.Properties[$propertyName]
        if ($property -and $null -ne $property.Value) {
            if ($property.Value -is [string]) { return $property.Value }
            return ($property.Value | ConvertTo-Json -Depth 30 -Compress)
        }
    }
    return $null
}

function Get-OptionalPropertyValue {
    param(
        $InputObject,
        [Parameter(Mandatory)][string]$Name
    )

    if ($null -eq $InputObject) { return $null }
    $property = $InputObject.PSObject.Properties[$Name]
    if (-not $property) { return $null }
    return $property.Value
}

function ConvertTo-IsoTimestamp {
    param($Value)

    if ($null -eq $Value) { return $null }
    if ($Value -is [DateTimeOffset]) { return $Value.ToString('o') }
    if ($Value -is [DateTime]) { return ([DateTimeOffset]$Value).ToString('o') }
    return [string]$Value
}

function ConvertTo-UtcDateTimeOffset {
    param([Parameter(Mandatory)]$Value)

    if ($Value -is [DateTimeOffset]) { return $Value.ToUniversalTime() }
    if ($Value -is [DateTime]) { return ([DateTimeOffset]$Value).ToUniversalTime() }
    return [DateTimeOffset]::Parse([string]$Value, [Globalization.CultureInfo]::InvariantCulture).ToUniversalTime()
}

function Test-IsSyntheticUserText {
    param([AllowEmptyString()][string]$Text)
    return $Text -match '(?is)^\s*(?:#\s*AGENTS\.md instructions\b|<external_codex_apps_open_page>|<environment_context>|<app-context>|<skills_instructions>|<permissions instructions>|<tools>|The following is the Codex agent history\b|The following is the Codex agent history added since\b)'
}

function Test-IsApprovalAssistantText {
    param([AllowEmptyString()][string]$Text)
    return $Text -match '(?is)^\s*\{\s*"risk_level"\s*:\s*"(?:low|medium|high)".*"outcome"\s*:\s*"(?:allow|deny|ask)"'
}

function Get-InferredTitle {
    param([Parameter(Mandatory)][System.Collections.IEnumerable]$Messages)

    $firstInput = $Messages | Where-Object { [string]$_.role -in @('user', 'orchestrator') } | Select-Object -First 1
    if (-not $firstInput) { return 'Untitled Codex Chat' }
    $text = ($firstInput.contents | ForEach-Object { $_.text }) -join ' '
    $text = [regex]::Replace($text, '<[^>]+>', ' ')
    $text = [regex]::Replace($text, '\s+', ' ').Trim()
    if (-not $text) { return 'Untitled Codex Chat' }
    if ($text.Length -gt 90) { $text = $text.Substring(0, 90).Trim() }
    return $text
}

function Get-UniqueOutputDirectory {
    param(
        [Parameter(Mandatory)][string]$DestinationRoot,
        [Parameter(Mandatory)][string]$FolderName
    )

    $candidate = Join-Path $DestinationRoot $FolderName
    if (-not (Test-Path -LiteralPath $candidate)) { return $candidate }
    for ($revision = 2; $revision -le 999; $revision++) {
        $candidate = Join-Path $DestinationRoot ('{0}_R{1:D2}' -f $FolderName, $revision)
        if (-not (Test-Path -LiteralPath $candidate)) { return $candidate }
    }
    throw "Es konnte kein freier Exportordner für '$FolderName' erzeugt werden."
}

function Write-ExportLog {
    param(
        [Parameter(Mandatory)][string]$LogPath,
        [Parameter(Mandatory)]$Entry
    )

    $line = ($Entry | ConvertTo-Json -Depth 20 -Compress) + [Environment]::NewLine
    [IO.File]::AppendAllText($LogPath, $line, $script:Utf8NoBom)
}

function Copy-SharedSnapshot {
    param(
        [Parameter(Mandatory)][string]$SourcePath,
        [Parameter(Mandatory)][string]$TargetPath
    )

    $shareMode = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
    $sourceStream = [IO.File]::Open($SourcePath, [IO.FileMode]::Open, [IO.FileAccess]::Read, $shareMode)
    try {
        $targetStream = [IO.File]::Open($TargetPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try {
            $sourceStream.CopyTo($targetStream)
            $targetStream.Flush($true)
        }
        finally {
            $targetStream.Dispose()
        }
    }
    finally {
        $sourceStream.Dispose()
    }
}

function Merge-SessionSnapshots {
    param(
        [Parameter(Mandatory)][object[]]$Sources,
        [Parameter(Mandatory)][string]$TargetPath
    )

    $fragmentSnapshots = [Collections.Generic.List[string]]::new()
    try {
        for ($index = 0; $index -lt $Sources.Count; $index++) {
            $fragmentPath = '{0}.fragment-{1:D3}' -f $TargetPath, ($index + 1)
            Copy-SharedSnapshot -SourcePath $Sources[$index].Path -TargetPath $fragmentPath
            $fragmentSnapshots.Add($fragmentPath)
        }

        $seenLines = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $writer = [IO.StreamWriter]::new($TargetPath, $false, $script:Utf8NoBom)
        $writer.NewLine = "`n"
        try {
            foreach ($fragmentPath in $fragmentSnapshots) {
                foreach ($line in [IO.File]::ReadLines($fragmentPath)) {
                    # session_meta markiert die Provenienzgrenze jedes Fragments und
                    # darf deshalb nicht durch Zeilen-Deduplikation verschwinden.
                    if ($line -match '"type"\s*:\s*"session_meta"' -or $seenLines.Add($line)) { $writer.WriteLine($line) }
                }
            }
            $writer.Flush()
        }
        finally { $writer.Dispose() }
    }
    finally {
        foreach ($fragmentPath in $fragmentSnapshots) {
            Remove-Item -LiteralPath $fragmentPath -Force -ErrorAction SilentlyContinue
        }
    }
}

function ConvertTo-Markdown {
    param(
        [Parameter(Mandatory)]$Document,
        [Parameter(Mandatory)][string]$RawSourceName
    )

    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add('---')
    $lines.Add("schema_version: `"$($Document.schema_version)`"")
    $lines.Add("session_id: `"$($Document.session.session_id)`"")
    $safeTitle = ([string]$Document.session.title).Replace('"', '\"')
    $lines.Add("title: `"$safeTitle`"")
    $lines.Add("environment: `"$($Document.session.environment)`"")
    $lines.Add("started_at: `"$($Document.session.started_at)`"")
    $lines.Add("exported_at: `"$($Document.export.exported_at)`"")
    $lines.Add("raw_source: `"$RawSourceName`"")
    $lines.Add('---')
    $lines.Add('')
    $lines.Add("# $($Document.session.title)")
    $lines.Add('')
    foreach ($message in $Document.messages) {
        $role = ([string]$message.role).ToUpperInvariant()
        $phase = if ($message.phase) { " · $($message.phase)" } else { '' }
        $time = if ($message.created_at) { " · $($message.created_at)" } else { '' }
        $lines.Add("## $($message.sequence). $role$phase$time")
        $lines.Add('')
        foreach ($content in $message.contents) {
            $textValue = Get-OptionalPropertyValue -InputObject $content -Name 'text'
            $rawValue = Get-OptionalPropertyValue -InputObject $content -Name 'raw'
            if ($null -ne $textValue) { $lines.Add([string]$textValue) }
            elseif ($null -ne $rawValue) {
                $lines.Add('```json')
                $lines.Add(($rawValue | ConvertTo-Json -Depth 30))
                $lines.Add('```')
            }
            $lines.Add('')
        }
    }
    return $lines -join [Environment]::NewLine
}

if (-not $Source) {
    $Source = Read-Host 'Was soll exportiert werden? [AKTUELL / Session-ID / vollständiger JSONL-Pfad]'
}
if (-not $Destination) {
    $Destination = Read-Host 'Wohin soll exportiert werden? [vollständiger Zielordner]'
}
if (-not $Source -or -not $Destination) {
    throw 'Quelle und Ziel sind erforderlich.'
}

$exportId = [guid]::NewGuid().ToString()
$exportedAt = [DateTimeOffset]::Now
$cutoff = if ($CutoffTimestampUtc) {
    [DateTimeOffset]::Parse($CutoffTimestampUtc, [Globalization.CultureInfo]::InvariantCulture).ToUniversalTime()
}
else {
    $exportedAt.ToUniversalTime()
}
$cutoffBasis = if ($CutoffTimestampUtc) { 'EXPLICIT_TIMESTAMP' } else { 'EXPORT_STARTED_AT' }
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$candidateProjectRoot = Split-Path -Parent $scriptRoot
$logRoot = if (Test-Path -LiteralPath (Join-Path $candidateProjectRoot 'CHAT_EXPORTER.ps1') -PathType Leaf) {
    Join-Path $candidateProjectRoot 'ENGINE\OUTPUT\_LOGS'
}
else {
    # Kopierte Test-Engines protokollieren nur im temporaeren Testordner.
    $scriptRoot
}
[void][IO.Directory]::CreateDirectory($logRoot)
$logPath = Join-Path $logRoot 'LOCAL_SESSION_EXPORT_LOG.jsonl'
$sourcePaths = @()
$outputDirectory = $null
$snapshotPath = $null

try {
    $sourceDescriptors = @(Resolve-SessionSources -Selection $Source)
    $sourcePaths = @($sourceDescriptors | ForEach-Object Path)
    if ($sourceDescriptors.Count -eq 0 -or @($sourcePaths | Where-Object { [IO.Path]::GetExtension($_) -ne '.jsonl' }).Count -gt 0) {
        throw 'Alle Quelldateien müssen Codex-Transkripte im JSONL-Format sein.'
    }

    $destinationRoot = [IO.Path]::GetFullPath($Destination.Trim().Trim('"'))
    if (-not (Test-Path -LiteralPath $destinationRoot -PathType Container)) {
        New-Item -ItemType Directory -Path $destinationRoot -Force | Out-Null
    }

    $snapshotPath = Join-Path $destinationRoot ('.codex-session-snapshot-{0}.jsonl' -f $exportId)
    Merge-SessionSnapshots -Sources $sourceDescriptors -TargetPath $snapshotPath

    $sessionMeta = $null
    $targetSessionId = [string]$sourceDescriptors[0].SessionId
    $currentThreadEligible = $false
    $currentThreadId = $null
    $currentThreadSource = $null
    $messages = [Collections.Generic.List[object]]::new()
    $seenMessageIds = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $excludedRecords = [Collections.Generic.List[object]]::new()
    $models = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $sourceLineCount = 0
    $lastTimestamp = $null

    # ReadAllLines schliesst den Dateihandle vor der Validierung. Dadurch kann
    # ein bei kontaminierten Mehrfach-Rollouts abgebrochener Lauf den temporaeren
    # Snapshot im catch-Block sicher entfernen.
    foreach ($line in [IO.File]::ReadAllLines($snapshotPath, $script:Utf8NoBom)) {
        $sourceLineCount++
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $record = $line | ConvertFrom-Json
        if ($record.timestamp) { $lastTimestamp = ConvertTo-IsoTimestamp -Value $record.timestamp }

        if ($record.type -eq 'session_meta') {
            $recordSessionId = Get-OptionalPropertyValue -InputObject $record.payload -Name 'session_id'
            if (-not $recordSessionId) { $recordSessionId = Get-OptionalPropertyValue -InputObject $record.payload -Name 'id' }
            if ([string]$recordSessionId -ne $targetSessionId) { throw 'Zusammengeführte Fragmente enthalten unterschiedliche Session-IDs.' }
            $currentThreadId = [string](Get-OptionalPropertyValue -InputObject $record.payload -Name 'id')
            if (-not $currentThreadId) { $currentThreadId = [string]$recordSessionId }
            $currentThreadSource = [string](Get-OptionalPropertyValue -InputObject $record.payload -Name 'thread_source')
            if (-not $currentThreadSource) { $currentThreadSource = 'user' }
            # Der gewaehlte Modus definiert die erlaubte Hauptthread-Provenienz.
            # Direkte Benutzerchats und orchestrierte Arbeitschats bleiben
            # dadurch getrennte, explizite Auswahlpolitiken.
            $currentThreadEligible = (
                $currentThreadId -eq $targetSessionId -and
                $currentThreadSource -in @($conversationDefinition.ThreadSources)
            )
            if (-not $currentThreadEligible) {
                $excludedRecords.Add([ordered]@{ reason = 'FOREIGN_THREAD_FRAGMENT'; thread_id = $currentThreadId; thread_source = $currentThreadSource })
            }
            if (-not $sessionMeta) {
                $sessionMeta = $record.payload
            }
            continue
        }
        if ($record.type -eq 'turn_context' -and $record.payload.model) {
            [void]$models.Add([string]$record.payload.model)
            continue
        }
        if (-not $currentThreadEligible) {
            $excludedRecords.Add([ordered]@{
                reason = 'FOREIGN_THREAD_RECORD'
                thread_id = $currentThreadId
                source_id = [string](Get-OptionalPropertyValue -InputObject $record.payload -Name 'id')
            })
            continue
        }

        if (
            $ConversationMode -eq 'Orchestrated' -and
            $record.type -eq 'response_item' -and
            $record.payload.type -eq 'function_call_output' -and
            [string]$record.payload.name -in @($conversationDefinition.DelegationTools)
        ) {
            if (-not $record.timestamp) { throw "SEMANTIC_GATE_FAIL: Delegation '$($record.payload.id)' hat keinen Zeitstempel." }
            $recordTimestamp = ConvertTo-UtcDateTimeOffset -Value $record.timestamp
            if ($recordTimestamp -gt $cutoff) {
                $excludedRecords.Add([ordered]@{ reason = 'AFTER_CUTOFF'; role = 'orchestrator'; source_id = [string]$record.payload.id })
                continue
            }
            $delegation = ConvertFrom-CodexDelegationRecord -Record $record
            if (-not $delegation) { continue }
            if (-not $seenMessageIds.Add($delegation.SourceId)) {
                $excludedRecords.Add([ordered]@{ reason = 'DUPLICATE_MESSAGE_ID_REPLAY'; role = 'orchestrator'; source_id = $delegation.SourceId })
                continue
            }
            $messages.Add([ordered]@{
                sequence = $messages.Count + 1
                source_id = $delegation.SourceId
                created_at = $recordTimestamp.ToString('o')
                role = 'orchestrator'
                phase = 'delegation'
                contents = @([ordered]@{ type = 'delegation_input'; text = $delegation.Text })
                source_session_id = $targetSessionId
                source_thread_id = $currentThreadId
                source_thread_source = $currentThreadSource
                orchestrator_thread_id = $delegation.SourceThreadId
                record_type = 'response_item'
                payload_type = 'function_call_output'
                content_types = @('delegation_input')
                content_item_kinds = @("orchestrator.$($delegation.ToolName)")
                visibility = 'ORCHESTRATOR_DELIVERED'
                selection_reason = 'VERIFIED_CODEX_DELEGATION'
            })
            continue
        }

        if ($record.type -ne 'response_item' -or $record.payload.type -ne 'message') { continue }

        $role = [string]$record.payload.role
        if ($role -notin @('user', 'assistant')) {
            $excludedRecords.Add([ordered]@{ reason = 'ROLE_NOT_HUMAN_VISIBLE'; role = $role; source_id = [string]$record.payload.id })
            continue
        }

        if (-not $record.timestamp) { throw "SEMANTIC_GATE_FAIL: Nachricht '$($record.payload.id)' hat keinen Zeitstempel." }
        $recordTimestamp = ConvertTo-UtcDateTimeOffset -Value $record.timestamp
        if ($recordTimestamp -gt $cutoff) {
            $excludedRecords.Add([ordered]@{ reason = 'AFTER_CUTOFF'; role = $role; source_id = [string]$record.payload.id })
            continue
        }

        $contentMetadata = Get-OptionalPropertyValue -InputObject $record.payload -Name 'internal_chat_message_metadata_passthrough'
        $contentKinds = @()
        if ($contentMetadata) {
            $contentKindsValue = Get-OptionalPropertyValue -InputObject $contentMetadata -Name 'content_item_kinds'
            if ($contentKindsValue) { $contentKinds = @($contentKindsValue | ForEach-Object { [string]$_ }) }
        }
        if ($role -eq 'user') {
            if ($contentKinds.Count -eq 0) {
                # Aeltere Codex-Rollouts enthalten fuer echte HUMAN-Nachrichten
                # noch kein content_item_kinds-Feld. Reine, vom Client
                # eingespeiste Kontextbloecke lassen sich dennoch eindeutig an
                # ihren XML-Huell-Tags erkennen und werden ausgeschlossen.
                $legacyTexts = @($record.payload.content | ForEach-Object {
                    $legacyText = Get-TextFromContent -Content $_
                    if ($null -ne $legacyText) { [string]$legacyText }
                })
                $legacyContextOnly = (
                    $legacyTexts.Count -gt 0 -and
                    @($legacyTexts | Where-Object {
                        $_ -notmatch '^\s*<(recommended_plugins|environment_context|external_codex_apps_open_page)>'
                    }).Count -eq 0
                )
                if ($legacyContextOnly) {
                    $excludedRecords.Add([ordered]@{
                        reason = 'LEGACY_CONTEXT_NOT_HUMAN'
                        role = $role
                        source_id = [string]$record.payload.id
                    })
                    continue
                }
                $contentKinds = @('user.legacy_text')
            }
            # Client-seitig eingeblendete Plugin-Empfehlungen sind kein HUMAN-Text.
            # Wie die anderen Kontextarten werden sie unten vollstaendig ausgeschlossen.
            $unknownKinds = @($contentKinds | Where-Object { $_ -notmatch '^user\.' -and $_ -notmatch '^(agents_md|environments|additional_content|plugins|skills)\.' })
            if ($unknownKinds.Count -gt 0) {
                throw "SEMANTIC_GATE_FAIL: USER-Nachricht '$($record.payload.id)' hat unbekannte content_item_kinds: $($unknownKinds -join ', ')."
            }
            if (@($contentKinds | Where-Object { $_ -notmatch '^user\.' }).Count -gt 0) {
                $excludedRecords.Add([ordered]@{ reason = 'CONTENT_ITEM_KIND_NOT_HUMAN'; role = $role; source_id = [string]$record.payload.id; kinds = $contentKinds })
                continue
            }
        }

        $contents = [Collections.Generic.List[object]]::new()
        $contentTypes = [Collections.Generic.List[string]]::new()
        foreach ($content in @($record.payload.content)) {
            $textValue = Get-TextFromContent -Content $content
            $contentType = if ($content.type) { [string]$content.type } else { 'unknown' }
            $allowedType = ($role -eq 'user' -and $contentType -eq 'input_text') -or ($role -eq 'assistant' -and $contentType -eq 'output_text')
            if ($null -ne $textValue -and $allowedType) {
                $contentTypes.Add($contentType)
                $contents.Add([ordered]@{
                    type = $contentType
                    text = [string]$textValue
                })
            }
        }
        if ($contents.Count -eq 0) {
            $excludedRecords.Add([ordered]@{ reason = 'CONTENT_TYPE_NOT_HUMAN_VISIBLE'; role = $role; source_id = [string]$record.payload.id })
            continue
        }
        $joinedText = ($contents | ForEach-Object { $_.text }) -join "`n"
        if ($role -eq 'user' -and (Test-IsSyntheticUserText -Text $joinedText)) {
            $excludedRecords.Add([ordered]@{ reason = 'SYNTHETIC_CONTEXT_INPUT'; role = $role; source_id = [string]$record.payload.id })
            continue
        }
        if ($role -eq 'assistant' -and (Test-IsApprovalAssistantText -Text $joinedText)) {
            $excludedRecords.Add([ordered]@{ reason = 'APPROVAL_REVIEW_OUTPUT'; role = $role; source_id = [string]$record.payload.id })
            continue
        }
        $phaseValue = Get-OptionalPropertyValue -InputObject $record.payload -Name 'phase'
        $phase = if ($null -eq $phaseValue) { $null } else { [string]$phaseValue }
        if ($role -eq 'assistant' -and $phase -and $phase -notin @('commentary', 'final_answer')) {
            $excludedRecords.Add([ordered]@{ reason = 'ASSISTANT_PHASE_NOT_HUMAN_VISIBLE'; role = $role; source_id = [string]$record.payload.id })
            continue
        }
        $sourceId = [string](Get-OptionalPropertyValue -InputObject $record.payload -Name 'id')
        if (-not $sourceId) { throw 'SEMANTIC_GATE_FAIL: HUMAN-sichtbare Nachricht ohne source_id.' }
        if (-not $seenMessageIds.Add($sourceId)) {
            $excludedRecords.Add([ordered]@{ reason = 'DUPLICATE_MESSAGE_ID_REPLAY'; role = $role; source_id = $sourceId })
            continue
        }
        $messages.Add([ordered]@{
            sequence = $messages.Count + 1
            source_id = $sourceId
            created_at = $recordTimestamp.ToString('o')
            role = $role
            phase = $phase
            contents = $contents.ToArray()
            source_session_id = $targetSessionId
            source_thread_id = $currentThreadId
            source_thread_source = $currentThreadSource
            orchestrator_thread_id = $null
            record_type = 'response_item'
            payload_type = 'message'
            content_types = $contentTypes.ToArray()
            content_item_kinds = $contentKinds
            visibility = 'HUMAN_VISIBLE'
            selection_reason = 'ROLE_CONTENT_PHASE_ALLOWLIST'
        })
    }

    # Fortsetzungs-Rollouts koennen fruehere, im ersten physischen Fragment
    # fehlende Hauptthread-Nachrichten nachliefern. Die Fragmentreihenfolge ist
    # deshalb keine verlaessliche Nachrichtenchronologie. Nach der globalen
    # source_id-Deduplikation wird die sichtbare Folge stabil nach dem
    # originalen Record-Zeitstempel geordnet.
    $messages = @($messages | Sort-Object -Stable -Property @{ Expression = { [DateTimeOffset]::Parse([string]$_.created_at, [Globalization.CultureInfo]::InvariantCulture) } })
    for ($messageIndex = 0; $messageIndex -lt $messages.Count; $messageIndex++) {
        $messages[$messageIndex].sequence = $messageIndex + 1
    }

    if (-not $sessionMeta) { throw 'Die JSONL-Datei enthält keinen session_meta-Datensatz.' }
    if ($messages.Count -eq 0) { throw 'Die JSONL-Datei enthält keine exportierbaren Nachrichten.' }
    if ($CutoffSourceId) {
        $cutoffMessages = @($messages | Where-Object source_id -eq $CutoffSourceId)
        if ($cutoffMessages.Count -ne 1 -or [string]$cutoffMessages[0].role -notin @($conversationDefinition.CutoffRoles)) {
            throw "SEMANTIC_GATE_FAIL: CutoffSourceId '$CutoffSourceId' ist keine eindeutige Eingabenachricht fuer den Modus '$ConversationMode'."
        }
        $cutoffMessageTime = [DateTimeOffset]::Parse([string]$cutoffMessages[0].created_at, [Globalization.CultureInfo]::InvariantCulture).ToUniversalTime()
        if ($cutoffMessageTime -ne $cutoff) {
            throw 'SEMANTIC_GATE_FAIL: CutoffSourceId und CutoffTimestampUtc bezeichnen nicht dieselbe Nachricht.'
        }
    }

    $resolvedTitle = if ($Title) { $Title.Trim() } else { Get-InferredTitle -Messages $messages }
    $startedAt = if ($sessionMeta.timestamp) { ConvertTo-IsoTimestamp -Value $sessionMeta.timestamp } else { $messages[0].created_at }
    $startDate = [DateTimeOffset]::Parse($startedAt).ToString('yyMMdd')
    $exportDate = $exportedAt.ToString('yyMMdd')
    $confirmedStem = if ($resolvedTitle -match '^X_[A-Z0-9_]+_GPT[0-9]{6}_EXP[0-9]{6}$') { $resolvedTitle } else { $null }
    $folderName = if ($confirmedStem) { $confirmedStem } else { '{0}_CODEX{1}_EXP{2}' -f (ConvertTo-NormalizedToken -Value $resolvedTitle), $startDate, $exportDate }
    $outputDirectory = Get-UniqueOutputDirectory -DestinationRoot $destinationRoot -FolderName $folderName
    New-Item -ItemType Directory -Path $outputDirectory | Out-Null

    $rawSourceName = if ($confirmedStem) { $confirmedStem + '__SOURCE_CODEX.jsonl' } else { 'SOURCE_CODEX.jsonl' }
    $rawTarget = Join-Path $outputDirectory $rawSourceName
    [IO.File]::Move($snapshotPath, $rawTarget)
    $snapshotPath = $null
    $sourceHash = (Get-FileHash -LiteralPath $rawTarget -Algorithm SHA256).Hash.ToLowerInvariant()

    $userCount = @($messages | Where-Object role -eq 'user').Count
    $orchestratorCount = @($messages | Where-Object role -eq 'orchestrator').Count
    $assistantCount = @($messages | Where-Object role -eq 'assistant').Count
    $internalCount = $messages.Count - $userCount - $orchestratorCount - $assistantCount
    $lastInput = @($messages | Where-Object { [string]$_.role -in @($conversationDefinition.CutoffRoles) } | Select-Object -Last 1)
    $document = [ordered]@{
        schema_version = $script:SchemaVersion
        export = [ordered]@{
            export_id = $exportId
            exporter = $script:ExporterName
            exporter_version = $script:ExporterVersion
            exported_at = $exportedAt.ToString('o')
            source_format = 'codex_jsonl'
            source_filename = if ($sourcePaths.Count -eq 1) { [IO.Path]::GetFileName($sourcePaths[0]) } else { ($sourcePaths | ForEach-Object { [IO.Path]::GetFileName($_) }) -join ' | ' }
            source_sha256 = $sourceHash
            normalized_folder_name = [IO.Path]::GetFileName($outputDirectory)
            include_internal = [bool]$IncludeInternal
            selection = [ordered]@{
                policy = [string]$conversationDefinition.Policy
                cutoff_at_utc = $cutoff.ToString('o')
                cutoff_basis = $cutoffBasis
                cutoff_source_id = if ($CutoffSourceId) { $CutoffSourceId } else { $null }
                main_thread_verified = $true
                human_visibility_verified = $true
                orchestrator_provenance_verified = ($ConversationMode -eq 'Orchestrated')
                chronology_verified = $true
                excluded_records = $excludedRecords.Count
                last_input_at_utc = if ($lastInput.Count -eq 1) { [string]$lastInput[0].created_at } else { $null }
                last_input_source_id = if ($lastInput.Count -eq 1) { [string]$lastInput[0].source_id } else { $null }
                last_input_role = if ($lastInput.Count -eq 1) { [string]$lastInput[0].role } else { $null }
                allowed_roles = @($conversationDefinition.AllowedRoles)
                allowed_content_types = @('input_text', 'delegation_input', 'output_text')
                allowed_assistant_phases = @('commentary', 'final_answer', 'implicit')
            }
        }
        session = [ordered]@{
            session_id = if (Get-OptionalPropertyValue -InputObject $sessionMeta -Name 'session_id') { [string](Get-OptionalPropertyValue -InputObject $sessionMeta -Name 'session_id') } else { [string](Get-OptionalPropertyValue -InputObject $sessionMeta -Name 'id') }
            title = $resolvedTitle
            provider = 'CODEX'
            environment = 'LOCAL'
            originator = if ($sessionMeta.originator) { [string]$sessionMeta.originator } else { $null }
            project_path = if ($sessionMeta.cwd) { [string]$sessionMeta.cwd } else { $null }
            started_at = $startedAt
            updated_at = $lastTimestamp
            model_provider = if ($sessionMeta.model_provider) { [string]$sessionMeta.model_provider } else { $null }
            models = @($models | Sort-Object)
        }
        messages = @($messages)
        integrity = [ordered]@{
            source_lines = $sourceLineCount
            message_count = $messages.Count
            user_message_count = $userCount
            orchestrator_message_count = $orchestratorCount
            assistant_message_count = $assistantCount
            internal_message_count = $internalCount
            source_sha256 = $sourceHash
        }
    }

    $jsonPath = Join-Path $outputDirectory $(if ($confirmedStem) { $confirmedStem + '__CHAT.json' } else { 'CHAT.json' })
    $markdownPath = Join-Path $outputDirectory $(if ($confirmedStem) { $confirmedStem + '__CHAT.md' } else { 'CHAT.md' })
    [IO.File]::WriteAllText($jsonPath, ($document | ConvertTo-Json -Depth 100), $script:Utf8NoBom)
    [IO.File]::WriteAllText($markdownPath, (ConvertTo-Markdown -Document $document -RawSourceName $rawSourceName), $script:Utf8NoBom)

    $outputFiles = @($jsonPath, $markdownPath, $rawTarget) | ForEach-Object {
        [ordered]@{
            path = $_
            sha256 = (Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash.ToLowerInvariant()
            bytes = (Get-Item -LiteralPath $_).Length
        }
    }
    $logEntry = [ordered]@{
        export_id = $exportId
        exported_at = $exportedAt.ToString('o')
        status = 'SUCCESS'
        session_id = $document.session.session_id
        title = $resolvedTitle
        source_path = $sourcePaths
        destination_path = $outputDirectory
        message_count = $messages.Count
        excluded_record_count = $excludedRecords.Count
        outputs = $outputFiles
    }
    Write-ExportLog -LogPath $logPath -Entry $logEntry

    [pscustomobject]@{
        status = 'SUCCESS'
        session_id = $document.session.session_id
        title = $resolvedTitle
        destination = $outputDirectory
        message_count = $messages.Count
        log = $logPath
    } | ConvertTo-Json -Depth 5
}
catch {
    if ($snapshotPath -and (Test-Path -LiteralPath $snapshotPath -PathType Leaf)) {
        Remove-Item -LiteralPath $snapshotPath -Force -ErrorAction SilentlyContinue
    }
    $failure = [ordered]@{
        export_id = $exportId
        exported_at = $exportedAt.ToString('o')
        status = 'FAILED'
        source_request = $Source
        source_path = $sourcePaths
        destination_request = $Destination
        destination_path = $outputDirectory
        error = $_.Exception.Message
    }
    Write-ExportLog -LogPath $logPath -Entry $failure
    throw
}
