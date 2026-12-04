[CmdletBinding()]
param(
    [string]$Source = 'AKTUELL',
    [string]$Destination,
    [string]$Title,
    [string]$CutoffTimestampUtc,
    [string]$CutoffSourceId,
    [string[]]$InputPaths = @(),
    [string[]]$OutputPaths = @(),
    [ValidateSet('Direct', 'Orchestrated')]
    [string]$ConversationMode = 'Direct',
    [switch]$IncludeInternal,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$entryPoint = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'CHAT_EXPORTER.ps1'
if ((Get-PSCallStack)[1].ScriptName -ne $entryPoint) {
    throw 'PREFLIGHT_REQUIRED: Archiv-Builder ueber CHAT_EXPORTER.ps1 und PREFLIGHT starten.'
}
$utf8NoBom = [Text.UTF8Encoding]::new($false)

function Get-Sha256Text {
    param([AllowEmptyString()][string]$Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($utf8NoBom.GetBytes($Text)))).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

. (Join-Path $PSScriptRoot 'EXPORT_NAMES.ps1')

function ConvertTo-UtcIsoString {
    param([Parameter(Mandatory)]$Value)
    $timestamp = if ($Value -is [DateTimeOffset]) {
        $Value.ToUniversalTime()
    }
    elseif ($Value -is [DateTime]) {
        ([DateTimeOffset]$Value).ToUniversalTime()
    }
    else {
        [DateTimeOffset]::Parse([string]$Value, [Globalization.CultureInfo]::InvariantCulture).ToUniversalTime()
    }
    return $timestamp.ToString('o')
}

function Get-UniqueDirectory {
    param([string]$Root, [string]$Name)
    $candidate = Join-Path $Root $Name
    if (-not (Test-Path -LiteralPath $candidate)) { return $candidate }
    for ($revision = 2; $revision -le 999; $revision++) {
        $candidate = Join-Path $Root ('{0}_R{1:D2}' -f $Name, $revision)
        if (-not (Test-Path -LiteralPath $candidate)) { return $candidate }
    }
    throw "Kein freier Archivname fuer '$Name'."
}

function Copy-DeclaredAssets {
    param([string]$Role, [string[]]$Paths, [string]$Folder, [string]$ArchivePath)
    $records = [Collections.Generic.List[object]]::new()
    $index = 0
    foreach ($requestedPath in $Paths) {
        $index++
        $fullPath = [IO.Path]::GetFullPath($requestedPath)
        if (-not (Test-Path -LiteralPath $fullPath)) {
            $records.Add([ordered]@{ role = $Role; original_path = $fullPath; stored_path = $null; status = 'MISSING'; size_bytes = $null; sha256 = $null; message_sequences = @() })
            continue
        }
        $item = Get-Item -LiteralPath $fullPath
        $files = if ($item.PSIsContainer) { @(Get-ChildItem -LiteralPath $fullPath -File -Recurse) } else { @($item) }
        foreach ($file in $files) {
            $relative = if ($item.PSIsContainer) { [IO.Path]::GetRelativePath($fullPath, $file.FullName) } else { $file.Name }
            $stored = ('ASSETS/{0}/{1:D3}_{2}/{3}' -f $Folder, $index, $item.Name, $relative).Replace('\', '/')
            $target = Join-Path $ArchivePath $stored
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $target))
            Copy-Item -LiteralPath $file.FullName -Destination $target
            $copied = Get-Item -LiteralPath $target
            $records.Add([ordered]@{
                role = $Role
                original_path = $file.FullName
                stored_path = $stored
                status = 'COPIED'
                size_bytes = $copied.Length
                sha256 = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant()
                message_sequences = @()
            })
        }
    }
    return @($records)
}

$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $Destination) { $Destination = Join-Path $projectRoot 'ENGINE\OUTPUT\EXPORTS' }
if (-not $DryRun -and (-not $CutoffTimestampUtc -or -not $CutoffSourceId)) {
    throw 'EXPORT_PRECHECK_FAIL: -CutoffTimestampUtc und -CutoffSourceId sind fuer den finalen Export erforderlich. Zuerst -DryRun ausfuehren und beide Vorschlaege binden.'
}
$engine = Join-Path $projectRoot 'EXPORTER_OPENAI\LOCAL_SESSION_EXPORTER.ps1'
$verifier = Join-Path $projectRoot 'ENGINE\VALIDATION\VERIFY_CHAT_ARCHIVE.ps1'
foreach ($required in @($engine, $verifier)) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { throw "Erforderliche Datei fehlt: $required" }
}

$stagingRoot = Join-Path ([IO.Path]::GetTempPath()) ('chat-exporter-v2-' + [guid]::NewGuid().ToString('N'))
$rawRoot = Join-Path $stagingRoot 'raw'
$archivePath = $null
try {
    [void][IO.Directory]::CreateDirectory($rawRoot)
    if ($IncludeInternal) {
        throw 'EXPORT_GATE_FAIL: -IncludeInternal ist mit einem HUMAN-sichtbaren Finalarchiv nicht vereinbar.'
    }
    $rawArguments = @{ Source = $Source; Destination = $rawRoot; ConversationMode = $ConversationMode }
    if ($Title) { $rawArguments.Title = $Title }
    if ($CutoffTimestampUtc) { $rawArguments.CutoffTimestampUtc = $CutoffTimestampUtc }
    if ($CutoffSourceId) { $rawArguments.CutoffSourceId = $CutoffSourceId }
    $rawResult = (& $engine @rawArguments | Out-String) | ConvertFrom-Json
    $rawArchive = [string]$rawResult.destination
    $legacyJsonPath = @(Get-ChildItem -LiteralPath $rawArchive -File -Filter '*CHAT.json')[0].FullName
    $legacyRawPath = @(Get-ChildItem -LiteralPath $rawArchive -File -Filter '*SOURCE_CODEX.jsonl')[0].FullName
    $legacy = Get-Content -LiteralPath $legacyJsonPath -Raw -Encoding UTF8 | ConvertFrom-Json

    $resolvedTitle = [string]$legacy.session.title
    $normalizedTitle = ConvertTo-NormalizedName $resolvedTitle
    $timeZone = [TimeZoneInfo]::FindSystemTimeZoneById('W. Europe Standard Time')
    $startedValue = $legacy.session.started_at
    $started = if ($startedValue -is [DateTimeOffset]) {
        $startedValue
    }
    elseif ($startedValue -is [DateTime]) {
        [DateTimeOffset]$startedValue
    }
    else {
        [DateTimeOffset]::Parse([string]$startedValue, [Globalization.CultureInfo]::InvariantCulture)
    }
    $startedLocal = [TimeZoneInfo]::ConvertTime($started, $timeZone)
    $exported = [DateTimeOffset]::UtcNow
    $exportedLocal = [TimeZoneInfo]::ConvertTime($exported, $timeZone)
    $archiveName = '{0}_GPT{1}_EXP{2}' -f $normalizedTitle, $startedLocal.ToString('yyMMdd'), $exportedLocal.ToString('yyMMdd_HHmm')
    $suggestedCutoffAtUtc = ConvertTo-UtcIsoString -Value $legacy.export.selection.last_input_at_utc

    if ($DryRun) {
        [ordered]@{
            gate = 'PRECHECK'
            result = 'READY'
            thread_id = [string]$legacy.session.session_id
            source = $Source
            resolved_title = $resolvedTitle
            normalized_title = $normalizedTitle
            archive_name = $archiveName
            proposed_sidebar_name_after_pass = 'X_' + $archiveName
            message_count = @($legacy.messages).Count
            suggested_cutoff_at_utc = $suggestedCutoffAtUtc
            suggested_cutoff_source_id = [string]$legacy.export.selection.last_input_source_id
            suggested_cutoff_role = [string]$legacy.export.selection.last_input_role
            excluded_source_records = [int]$legacy.export.selection.excluded_records
            declared_inputs = @($InputPaths)
            declared_outputs = @($OutputPaths)
            next_action = "Erneut ohne -DryRun, mit -Title '$resolvedTitle', -CutoffTimestampUtc '$suggestedCutoffAtUtc' und -CutoffSourceId '$([string]$legacy.export.selection.last_input_source_id)' ausfuehren."
        } | ConvertTo-Json -Depth 10
        return
    }

    if (-not $Title) {
        throw "EXPORT_PRECHECK_FAIL: -Title ist fuer den finalen Export erforderlich. Zuerst -DryRun ausfuehren und den vorgeschlagenen Titel bestaetigen oder verbessern."
    }

    $destinationRoot = [IO.Path]::GetFullPath($Destination.Trim().Trim('"'))
    [void][IO.Directory]::CreateDirectory($destinationRoot)
    $archivePath = Get-UniqueDirectory -Root $destinationRoot -Name $archiveName
    [void][IO.Directory]::CreateDirectory((Join-Path $archivePath 'ASSETS\INPUTS'))
    [void][IO.Directory]::CreateDirectory((Join-Path $archivePath 'ASSETS\OUTPUTS'))

    $messages = [Collections.Generic.List[object]]::new()
    foreach ($message in @($legacy.messages)) {
        $parts = [Collections.Generic.List[string]]::new()
        foreach ($content in @($message.contents)) {
            $textProperty = $content.PSObject.Properties['text']
            $rawProperty = $content.PSObject.Properties['raw']
            if ($null -ne $textProperty -and $null -ne $textProperty.Value) { $parts.Add([string]$textProperty.Value) }
            elseif ($null -ne $rawProperty -and $null -ne $rawProperty.Value) { $parts.Add(($rawProperty.Value | ConvertTo-Json -Depth 30)) }
        }
        $text = [string]::Join("`n", $parts)
        $phase = [string]$message.phase
        if (-not $phase) { $phase = if ([string]$message.role -eq 'assistant') { 'final_answer' } else { 'user' } }
        $messages.Add([ordered]@{
            sequence = [int]$message.sequence
            source_id = $message.source_id
            timestamp_utc = $message.created_at
            role = [string]$message.role
            phase = $phase
            content = $text
            content_sha256 = Get-Sha256Text $text
            provenance = [ordered]@{
                source_session_id = [string]$message.source_session_id
                source_thread_id = [string]$message.source_thread_id
                source_thread_source = [string]$message.source_thread_source
                orchestrator_thread_id = [string]$message.orchestrator_thread_id
                record_type = [string]$message.record_type
                payload_type = [string]$message.payload_type
                content_types = @($message.content_types)
                content_item_kinds = @($message.content_item_kinds)
                visibility = [string]$message.visibility
                selection_reason = [string]$message.selection_reason
            }
        })
    }

    $fingerprintParts = [Collections.Generic.List[string]]::new()
    foreach ($message in $messages) { $fingerprintParts.Add(([string]$message.role + [char]0 + [string]$message.content)) }
    $fingerprint = Get-Sha256Text ([string]::Join([char]1, $fingerprintParts))
    $chat = [ordered]@{
        schema_version = '2.2.0'
        metadata = [ordered]@{
            title = $resolvedTitle
            normalized_title = $normalizedTitle
            archive_name = $archiveName
            thread_id = [string]$legacy.session.session_id
            model_family = 'GPT'
            model_provider = [string]$legacy.session.model_provider
            models = @($legacy.session.models)
            source_created_at_utc = $started.ToUniversalTime().ToString('o')
            export_time_utc = $exported.ToString('o')
            export_time_local = $exportedLocal.ToString('o')
            timezone = 'Europe/Zurich'
            session_source = @($legacy.export.source_filename)
            source_originator = [string]$legacy.session.originator
            selection = [ordered]@{
                policy = [string]$legacy.export.selection.policy
                cutoff_at_utc = ConvertTo-UtcIsoString -Value $legacy.export.selection.cutoff_at_utc
                cutoff_basis = [string]$legacy.export.selection.cutoff_basis
                cutoff_source_id = [string]$legacy.export.selection.cutoff_source_id
                main_thread_verified = [bool]$legacy.export.selection.main_thread_verified
                human_visibility_verified = [bool]$legacy.export.selection.human_visibility_verified
                orchestrator_provenance_verified = [bool]$legacy.export.selection.orchestrator_provenance_verified
                chronology_verified = [bool]$legacy.export.selection.chronology_verified
                excluded_records = [int]$legacy.export.selection.excluded_records
            }
            statistics = [ordered]@{
                messages_total = $messages.Count
                user_messages = @($messages | Where-Object role -eq 'user').Count
                orchestrator_messages = @($messages | Where-Object role -eq 'orchestrator').Count
                assistant_messages = @($messages | Where-Object role -eq 'assistant').Count
            }
            integrity = [ordered]@{
                message_hash_algorithm = 'SHA-256 over UTF-8 message content without BOM'
                transcript_fingerprint_algorithm = 'SHA-256 over role + NUL + content records joined by SOH'
                transcript_fingerprint = $fingerprint
            }
        }
        messages = @($messages)
    }

    $jsonPath = Join-Path $archivePath 'CHAT_EXPORT.json'
    [IO.File]::WriteAllText($jsonPath, ($chat | ConvertTo-Json -Depth 40), $utf8NoBom)
    $markdown = [Text.StringBuilder]::new()
    [void]$markdown.AppendLine("# CHAT EXPORT — $resolvedTitle")
    [void]$markdown.AppendLine()
    [void]$markdown.AppendLine("- Archivname: $archiveName")
    [void]$markdown.AppendLine("- Session-ID: $([string]$legacy.session.session_id)")
    [void]$markdown.AppendLine("- Export: $($exportedLocal.ToString('o'))")
    [void]$markdown.AppendLine('- Zeitzone: Europe/Zurich')
    [void]$markdown.AppendLine("- Nachrichten: $($messages.Count)")
    [void]$markdown.AppendLine("- Transkript-Fingerprint: $fingerprint")
    [void]$markdown.AppendLine()
    [void]$markdown.AppendLine('## Nachrichten')
    foreach ($message in $messages) {
        $number = '{0:D4}' -f [int]$message.sequence
        [void]$markdown.AppendLine()
        [void]$markdown.AppendLine("### MESSAGE $number — $(([string]$message.role).ToUpperInvariant()) / $([string]$message.phase)")
        [void]$markdown.AppendLine()
        [void]$markdown.AppendLine("- SHA-256: $([string]$message.content_sha256)")
        [void]$markdown.AppendLine()
        [void]$markdown.AppendLine("<!-- MESSAGE_${number}_TEXT_BEGIN -->")
        [void]$markdown.Append([string]$message.content)
        [void]$markdown.AppendLine()
        [void]$markdown.AppendLine("<!-- MESSAGE_${number}_TEXT_END -->")
    }
    $markdownPath = Join-Path $archivePath 'CHAT_EXPORT.md'
    [IO.File]::WriteAllText($markdownPath, $markdown.ToString(), $utf8NoBom)

    $rawTarget = Join-Path $archivePath 'SOURCE_CODEX.jsonl'
    Copy-Item -LiteralPath $legacyRawPath -Destination $rawTarget
    $inputRecords = @(Copy-DeclaredAssets -Role 'INPUT' -Paths $InputPaths -Folder 'INPUTS' -ArchivePath $archivePath)
    $outputRecords = @(Copy-DeclaredAssets -Role 'OUTPUT' -Paths $OutputPaths -Folder 'OUTPUTS' -ArchivePath $archivePath)
    $manifest = [ordered]@{
        schema_version = '2.0.0'
        archive_id = $archiveName
        created_at_utc = $exported.ToString('o')
        transcript = [ordered]@{
            markdown = [ordered]@{ stored_path = 'CHAT_EXPORT.md'; size_bytes = (Get-Item $markdownPath).Length; sha256 = (Get-FileHash $markdownPath -Algorithm SHA256).Hash.ToLowerInvariant() }
            json = [ordered]@{ stored_path = 'CHAT_EXPORT.json'; size_bytes = (Get-Item $jsonPath).Length; sha256 = (Get-FileHash $jsonPath -Algorithm SHA256).Hash.ToLowerInvariant() }
            transcript_fingerprint = $fingerprint
        }
        source_raw = [ordered]@{ stored_path = 'SOURCE_CODEX.jsonl'; size_bytes = (Get-Item $rawTarget).Length; sha256 = (Get-FileHash $rawTarget -Algorithm SHA256).Hash.ToLowerInvariant(); status = 'COPIED' }
        inputs = $inputRecords
        outputs = [ordered]@{ repository_snapshots = @(); files = $outputRecords; detection = 'Explizite -OutputPaths; fehlende Pfade erzwingen Gate FAIL.' }
        path_history = @()
        references = @()
        archive_tooling = [ordered]@{ verifier = 'VERIFY_CHAT_ARCHIVE.ps1'; builder_source = 'CHAT_EXPORTER/ENGINE/BUILDERS/BUILD_CODEX_CHAT_EXPORT.ps1'; sidebar_prefix = 'X_' }
    }
    $manifestPath = Join-Path $archivePath 'ASSETS\ASSET_MANIFEST.json'
    [IO.File]::WriteAllText($manifestPath, ($manifest | ConvertTo-Json -Depth 40), $utf8NoBom)
    Copy-Item -LiteralPath $verifier -Destination (Join-Path $archivePath 'VERIFY_CHAT_ARCHIVE.ps1')

    try {
        $null = & (Join-Path $archivePath 'VERIFY_CHAT_ARCHIVE.ps1') -ArchivePath $archivePath
    }
    catch {
        $failedReportPath = Join-Path $archivePath 'VERIFY_REPORT.json'
        $failureSummary = if (Test-Path -LiteralPath $failedReportPath -PathType Leaf) {
            $failedReport = Get-Content -LiteralPath $failedReportPath -Raw | ConvertFrom-Json
            (@($failedReport.failures | ForEach-Object { "{0}: {1}" -f $_.code, $_.detail }) -join ' | ')
        }
        else { 'VERIFY_REPORT.json fehlt.' }
        throw "EXPORT_GATE_FAIL: Verifikation fehlgeschlagen. Archiv bleibt zur Diagnose erhalten: $archivePath. VERIFY_REPORT.json lesen, Ursache beheben und den Export ab PRECHECK neu starten. $failureSummary $($_.Exception.Message)"
    }
    $report = Get-Content -LiteralPath (Join-Path $archivePath 'VERIFY_REPORT.json') -Raw | ConvertFrom-Json
    if ([string]$report.result -ne 'PASS') { throw "EXPORT_GATE_FAIL: Unerwartetes Ergebnis '$($report.result)'. Ab PRECHECK neu starten." }

    $inputBytes = [int64]0
    foreach ($record in $inputRecords) {
        if ($record.status -eq 'COPIED') { $inputBytes += $record.size_bytes }
    }
    $outputBytes = [int64]0
    foreach ($record in $outputRecords) {
        if ($record.status -eq 'COPIED') { $outputBytes += $record.size_bytes }
    }

    [ordered]@{
        gate = 'FINAL'
        result = 'PASS'
        thread_id = [string]$legacy.session.session_id
        archive_path = $archivePath
        archive_name = (Split-Path -Leaf $archivePath)
        proposed_sidebar_name = 'X_' + (Split-Path -Leaf $archivePath)
        message_count = $messages.Count
        inputs_copied = @($inputRecords | Where-Object status -eq 'COPIED').Count
        input_bytes = $inputBytes
        output_bytes = $outputBytes
        outputs_copied = @($outputRecords | Where-Object status -eq 'COPIED').Count
        verification_report = Join-Path $archivePath 'VERIFY_REPORT.json'
    } | ConvertTo-Json -Depth 10
}
finally {
    if (Test-Path -LiteralPath $stagingRoot) { Remove-Item -LiteralPath $stagingRoot -Recurse -Force }
}
