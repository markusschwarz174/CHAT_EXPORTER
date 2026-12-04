#Requires -Version 7.0
<#
.SYNOPSIS
Exportiert einen Claude-Code-Chat als selbsttragendes, pruefbares Archiv.

.DESCRIPTION
Liest die lokale Claude-Sitzungsdatei (JSONL) und erzeugt im Zielordner:

  <TITEL>_CLAUDE<STARTDATUM>_EXP<EXPORTDATUM>_<HHMM>/
    CHAT_EXPORT.md, CHAT_EXPORT.json
    ASSETS/INPUTS, ASSETS/OUTPUTS, ASSETS/ASSET_MANIFEST.json
    VERIFY_CHAT_ARCHIVE.ps1, VERIFY_REPORT.json

Sichtbare Nachrichten:
  HUMAN             eigene Prompts, auch waehrend der Arbeit nachgeschobene (queued)
  interrupt_marker  "[Request interrupted by user]"
  ASSISTANT         Textbloecke; 'commentary', wenn im selben Turn noch ein
                    Tool-Aufruf folgt, sonst 'final_answer'
Ausgeschlossen: Systemprompt, system-reminder-Anhaenge, Thinking, Tool-Aufrufe,
Tool-Ausgaben, Task-Meldungen, Kontext-Zusammenfassungen, Sidechains.

Assets werden automatisch erkannt:
  INPUT           per @ angehaengte Dateien, eingefuegte Bilder, -InputPaths
  OUTPUT          Dateien aus Write/Edit/MultiEdit/NotebookEdit, -OutputPaths
  REFERENCE_ONLY  gelesene Dateien, Webabrufe, Websuchen, Scratchpad-Dateien,
                  Pfade aus -IgnorePaths
Dateien, die nur per Shell entstanden sind, erkennt das Script nicht.
Diese mit -OutputPaths angeben.

Ohne -CutoffLine endet der Export mit der letzten HUMAN-Nachricht der Datei,
im laufenden Chat also mit der Exportanweisung.

#>
[CmdletBinding()]
param(
    [string]$SessionId,
    [string]$SessionPath,
    [string]$TargetBase,
    [string]$Title,
    [string]$NormalizedTitle,
    [int]$CutoffLine,
    [int]$ExpectedMessages,
    [string[]]$InputPaths = @(),
    [string[]]$OutputPaths = @(),
    [string[]]$IgnorePaths = @(),
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$entryPoint = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'CHAT_EXPORTER.ps1'
if ((Get-PSCallStack)[1].ScriptName -ne $entryPoint) {
    throw 'PREFLIGHT_REQUIRED: Archiv-Builder ueber CHAT_EXPORTER.ps1 und PREFLIGHT starten.'
}
# Claude-Code-JSONL-Eintraege haben je nach Version und Typ unterschiedliche
# Felder (isSidechain, isMeta, origin, attachment.*). Der Builder liest sie
# bewusst tolerant. CHAT_EXPORTER.ps1 setzt StrictMode Latest, und das erbt
# dieser Scope; ohne Abschalten bricht jeder Zugriff auf ein fehlendes Feld ab.
Set-StrictMode -Off

function Get-Sha256Text {
    param([AllowEmptyString()][string]$Text)
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $sha.Dispose()
    }
}

function Get-LocalIso {
    param([datetime]$UtcValue, [System.TimeZoneInfo]$TimeZone)
    $local = [System.TimeZoneInfo]::ConvertTimeFromUtc($UtcValue.ToUniversalTime(), $TimeZone)
    $offset = $TimeZone.GetUtcOffset($UtcValue)
    return [DateTimeOffset]::new($local, $offset).ToString('o')
}

function ConvertTo-UtcDate {
    param([string]$Value)
    return [DateTime]::Parse(
        $Value,
        [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal
    )
}

. (Join-Path $PSScriptRoot 'EXPORT_NAMES.ps1')

function Get-SafeLeaf {
    param([string]$Path)
    $leaf = Split-Path -Leaf $Path
    return [regex]::Replace($leaf, '[^\w\.\-]+', '_')
}

function Test-PathListed {
    param([string]$Path, [string[]]$List)
    foreach ($item in $List) {
        if ([string]::Equals([IO.Path]::GetFullPath($item), [IO.Path]::GetFullPath($Path), [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }
    return $false
}

$timeZone = [System.TimeZoneInfo]::FindSystemTimeZoneById('W. Europe Standard Time')
$exportUtc = [DateTime]::UtcNow
$exportLocal = [System.TimeZoneInfo]::ConvertTimeFromUtc($exportUtc, $timeZone)
$projectsRoot = Join-Path $env:USERPROFILE '.claude\projects'
$scratchMarker = '\AppData\Local\Temp\claude\'
$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $TargetBase) { $TargetBase = Join-Path $projectRoot 'ENGINE\OUTPUT\EXPORTS' }

# --- Sitzungsdatei bestimmen -------------------------------------------------
if (-not $SessionPath) {
    if ($SessionId) {
        $found = @(Get-ChildItem -LiteralPath $projectsRoot -Directory | ForEach-Object {
            Get-ChildItem -LiteralPath $_.FullName -Filter "$SessionId.jsonl" -File
        })
        if ($found.Count -ne 1) { throw "Session $SessionId found $($found.Count) times under $projectsRoot" }
        $SessionPath = $found[0].FullName
    }
    else {
        $SessionPath = (Get-ChildItem -LiteralPath $projectsRoot -Directory |
            ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Filter '*.jsonl' -File } |
            Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1).FullName
    }
}
if (-not (Test-Path -LiteralPath $SessionPath -PathType Leaf)) { throw "Session file not found: $SessionPath" }
$SessionPath = (Resolve-Path -LiteralPath $SessionPath).Path
if (-not $SessionId) { $SessionId = [IO.Path]::GetFileNameWithoutExtension($SessionPath) }

# --- Ereignisse aus der Sitzungsdatei lesen ----------------------------------
$sourceLines = [IO.File]::ReadAllLines($SessionPath, [Text.UTF8Encoding]::new($false))
$events = [Collections.Generic.List[object]]::new()
$titles = [Collections.Generic.List[string]]::new()
$models = @{}
$compactions = 0

function Add-Event {
    param([int]$Line, [string]$Kind, [string]$Timestamp, [hashtable]$Data = @{})
    $item = [ordered]@{ line = $Line; kind = $Kind; timestamp = $Timestamp }
    foreach ($key in $Data.Keys) { $item[$key] = $Data[$key] }
    $script:events.Add([pscustomobject]$item)
}

for ($index = 0; $index -lt $sourceLines.Length; $index++) {
    $lineNumber = $index + 1
    try {
        $record = $sourceLines[$index] | ConvertFrom-Json -Depth 100 -DateKind String
    }
    catch {
        continue
    }
    if ($record.isSidechain) { continue }

    switch ([string]$record.type) {
        'custom-title' { if ($record.customTitle) { $titles.Add([string]$record.customTitle) } }
        'summary' { if ($record.summary -and $titles.Count -eq 0) { $titles.Add([string]$record.summary) } }

        'attachment' {
            $att = $record.attachment
            if ($att.type -eq 'queued_command' -and $att.commandMode -eq 'prompt' -and
                ($null -eq $att.origin -or $att.origin.kind -eq 'human')) {
                Add-Event $lineNumber 'human' ([string]$(if ($att.timestamp) { $att.timestamp } else { $record.timestamp })) @{ text = [string]$att.prompt; source = 'queued_command' }
            }
            elseif ($att.type -eq 'file' -and $att.filename) {
                Add-Event $lineNumber 'input_file' ([string]$record.timestamp) @{ path = [string]$att.filename }
            }
        }

        'user' {
            if ($record.isMeta) { continue }
            if ($record.isCompactSummary) { $compactions++; continue }
            $content = $record.message.content
            $isHuman = $record.origin.kind -eq 'human'
            if ($content -is [string]) {
                if ($isHuman) { Add-Event $lineNumber 'human' ([string]$record.timestamp) @{ text = $content; source = 'prompt' } }
                continue
            }
            $blocks = @($content)
            if (@($blocks | Where-Object { $_.type -eq 'tool_result' }).Count -gt 0) { continue }
            $texts = @($blocks | Where-Object { $_.type -eq 'text' } | ForEach-Object { [string]$_.text })
            $images = @($blocks | Where-Object { $_.type -eq 'image' -and $_.source.type -eq 'base64' })
            $joined = [string]::Join("`n", $texts)
            if ($isHuman) {
                Add-Event $lineNumber 'human' ([string]$record.timestamp) @{ text = $joined; source = 'prompt'; images = $images }
            }
            elseif ($images.Count -eq 0 -and $joined -match '^\[Request interrupted by user[^\]]*\]$') {
                Add-Event $lineNumber 'interrupt' ([string]$record.timestamp) @{ text = $joined }
            }
        }

        'assistant' {
            $model = [string]$record.message.model
            if ($model -and $model -ne '<synthetic>') { $models[$model] = 1 + [int]$models[$model] }
            foreach ($block in @($record.message.content)) {
                if ($block.type -eq 'text' -and -not [string]::IsNullOrEmpty([string]$block.text)) {
                    Add-Event $lineNumber 'assistant_text' ([string]$record.timestamp) @{ text = [string]$block.text }
                }
                elseif ($block.type -eq 'tool_use') {
                    Add-Event $lineNumber 'tool_use' ([string]$record.timestamp) @{ name = [string]$block.name; input = $block.input }
                }
            }
        }
    }
}

# --- Cutoff ------------------------------------------------------------------
$humanEvents = @($events | Where-Object { $_.kind -eq 'human' })
if ($humanEvents.Count -eq 0) { throw 'No HUMAN messages found in session.' }
if (-not $CutoffLine) { $CutoffLine = $humanEvents[-1].line }
$cutoffHuman = @($humanEvents | Where-Object { $_.line -le $CutoffLine })
if ($cutoffHuman.Count -eq 0) { throw "No HUMAN message at or before line $CutoffLine" }

# Per @ angehaengte Dateien folgen ihrem Prompt; sie gehoeren noch dazu.
$inScope = [Collections.Generic.List[object]]::new()
$afterCutoff = $false
foreach ($ev in $events) {
    if ($ev.line -le $CutoffLine) { $inScope.Add($ev); continue }
    if (-not $afterCutoff -and $ev.kind -eq 'input_file') { $inScope.Add($ev); continue }
    $afterCutoff = $true
}

# --- Nachrichten bilden, Assets sammeln --------------------------------------
$messages = [Collections.Generic.List[object]]::new()
$inputCandidates = [ordered]@{}
$outputCandidates = [ordered]@{}
$references = [ordered]@{}
$imageInputs = [Collections.Generic.List[object]]::new()
$sequence = 0
$currentHumanSeq = 0

function Add-Candidate {
    param($Table, [string]$Key, [int]$Seq, [hashtable]$Extra = @{})
    if (-not $Table.Contains($Key)) {
        $Table[$Key] = [ordered]@{ path = $Key; sequences = [Collections.Generic.List[int]]::new() }
        foreach ($k in $Extra.Keys) { $Table[$Key][$k] = $Extra[$k] }
    }
    if ($Seq -gt 0 -and -not $Table[$Key].sequences.Contains($Seq)) { $Table[$Key].sequences.Add($Seq) }
}

for ($i = 0; $i -lt $inScope.Count; $i++) {
    $ev = $inScope[$i]
    if ($ev.kind -eq 'input_file') {
        Add-Candidate $inputCandidates $ev.path $currentHumanSeq
        continue
    }
    if ($ev.kind -eq 'tool_use') {
        $name = $ev.name
        $in = $ev.input
        $filePath = if ($in.file_path) { [string]$in.file_path } elseif ($in.notebook_path) { [string]$in.notebook_path } else { $null }
        if ($name -in @('Write', 'Edit', 'MultiEdit', 'NotebookEdit') -and $filePath) {
            Add-Candidate $outputCandidates $filePath $currentHumanSeq
        }
        elseif ($name -eq 'Read' -and $filePath) {
            Add-Candidate $references $filePath $currentHumanSeq @{ note = 'Im Chat gelesene Datei.' }
        }
        elseif ($name -eq 'WebFetch' -and $in.url) {
            Add-Candidate $references ([string]$in.url) $currentHumanSeq @{ note = 'Webabruf.' }
        }
        elseif ($name -eq 'WebSearch' -and $in.query) {
            Add-Candidate $references ('websearch:' + [string]$in.query) $currentHumanSeq @{ note = 'Websuche.' }
        }
        continue
    }

    if ($ev.kind -eq 'human') { $role = 'user'; $phase = 'user' }
    elseif ($ev.kind -eq 'interrupt') { $role = 'user'; $phase = 'interrupt_marker' }
    else {
        $role = 'assistant'
        $phase = 'final_answer'
        for ($j = $i + 1; $j -lt $inScope.Count; $j++) {
            if ($inScope[$j].kind -in @('human', 'interrupt')) { break }
            if ($inScope[$j].kind -eq 'tool_use') { $phase = 'commentary'; break }
        }
    }

    $sequence++
    if ($ev.kind -eq 'human') { $currentHumanSeq = $sequence }
    $utc = ConvertTo-UtcDate -Value $ev.timestamp
    $message = [ordered]@{
        sequence = $sequence
        source_record_line = $ev.line
        timestamp_utc = $utc.ToString('o')
        timestamp_local = Get-LocalIso -UtcValue $utc -TimeZone $timeZone
        role = $role
        phase = $phase
        content = [string]$ev.text
        content_sha256 = Get-Sha256Text -Text ([string]$ev.text)
    }
    if ($ev.kind -eq 'human' -and $ev.source -eq 'queued_command') { $message.source = 'queued_command' }
    if ($ev.kind -eq 'human' -and $ev.images) {
        $n = 0
        foreach ($image in @($ev.images)) {
            $n++
            $ext = switch ([string]$image.source.media_type) { 'image/jpeg' { 'jpg' } 'image/gif' { 'gif' } 'image/webp' { 'webp' } default { 'png' } }
            $imageInputs.Add([ordered]@{ sequence = $sequence; name = ('IMAGE_MSG{0:D4}_{1}.{2}' -f $sequence, $n, $ext); data = [string]$image.source.data })
        }
    }
    $messages.Add($message)
}

if ($ExpectedMessages -and $messages.Count -ne $ExpectedMessages) {
    throw "Expected $ExpectedMessages visible messages through cutoff, found $($messages.Count)"
}

foreach ($path in $InputPaths) { Add-Candidate $inputCandidates ([IO.Path]::GetFullPath($path)) $currentHumanSeq }
foreach ($path in $OutputPaths) { Add-Candidate $outputCandidates ([IO.Path]::GetFullPath($path)) 0 }

# --- Namen und Metadaten -----------------------------------------------------
if (-not $Title) {
    $Title = if ($titles.Count -gt 0) { $titles[$titles.Count - 1] } else {
        $first = ([string]$humanEvents[0].text).Trim() -replace '\s+', ' '
        if ($first.Length -gt 60) { $first.Substring(0, 60) } else { $first }
    }
}
if ($NormalizedTitle -and $NormalizedTitle -cnotmatch '^[A-Z0-9]+(?:_[A-Z0-9]+)*$') {
    throw '-NormalizedTitle muss aus Grossbuchstaben, Ziffern und einzelnen Unterstrichen bestehen. Freitext mit -Title uebergeben.'
}
if (-not $NormalizedTitle) { $NormalizedTitle = ConvertTo-NormalizedName -Text $Title }
$startUtc = ConvertTo-UtcDate -Value ([string]$messages[0].timestamp_utc)
$startLocal = [System.TimeZoneInfo]::ConvertTimeFromUtc($startUtc, $timeZone)
$archiveName = $NormalizedTitle + '_CLAUDE' + $startLocal.ToString('yyMMdd') + '_EXP' + $exportLocal.ToString('yyMMdd_HHmm')
$archivePath = Join-Path $TargetBase $archiveName
$lastMessage = $messages[$messages.Count - 1]
$cutoffUtc = ConvertTo-UtcDate -Value ([string]$lastMessage.timestamp_utc)
$modelList = @($models.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { $_.Key })

# Scratchpad-Dateien und -IgnorePaths werden nicht kopiert, nur referenziert.
foreach ($key in @($outputCandidates.Keys)) {
    $candidate = $outputCandidates[$key]
    $note = $null
    if ($key.Contains($scratchMarker)) { $note = 'Scratchpad-Datei der Sitzung; temporaer, nicht archiviert.' }
    elseif (Test-PathListed $key $IgnorePaths) { $note = 'Von HUMAN mit IGNORE bewusst ausgelassen.' }
    if ($note) {
        Add-Candidate $references $key 0 @{ note = $note }
        foreach ($s in $candidate.sequences) { if (-not $references[$key].sequences.Contains($s)) { $references[$key].sequences.Add($s) } }
        $outputCandidates.Remove($key)
    }
}
foreach ($key in @($inputCandidates.Keys)) {
    if (Test-PathListed $key $IgnorePaths) {
        Add-Candidate $references $key 0 @{ note = 'Von HUMAN mit IGNORE bewusst ausgelassen.' }
        $inputCandidates.Remove($key)
    }
}
foreach ($key in @($references.Keys)) {
    if ($inputCandidates.Contains($key) -or $outputCandidates.Contains($key)) { $references.Remove($key) }
}
if ($references.Contains($SessionPath)) { $references.Remove($SessionPath) }

$statistics = [ordered]@{
    messages_total = $messages.Count
    user_messages = @($messages | Where-Object { $_.phase -eq 'user' }).Count
    queued_user_messages = @($messages | Where-Object { $_.source -eq 'queued_command' }).Count
    interrupt_markers = @($messages | Where-Object { $_.phase -eq 'interrupt_marker' }).Count
    assistant_commentary = @($messages | Where-Object { $_.phase -eq 'commentary' }).Count
    assistant_final_answers = @($messages | Where-Object { $_.phase -eq 'final_answer' }).Count
    context_compactions = $compactions
}

if ($DryRun) {
    [ordered]@{
        gate = 'PRECHECK'
        result = 'READY'
        dry_run = $true
        proposed_sidebar_name_after_pass = 'X_' + $archiveName
        thread_id = $SessionId
        session_source = $SessionPath
        title = $Title
        archive_name = $archiveName
        archive_path = $archivePath
        archive_exists = (Test-Path -LiteralPath $archivePath)
        cutoff_line = $CutoffLine
        cutoff_message_preview = ([string]$lastMessage.content).Substring(0, [Math]::Min(120, ([string]$lastMessage.content).Length))
        statistics = $statistics
        models = $modelList
        inputs = @($inputCandidates.Keys) + @($imageInputs | ForEach-Object { 'image:' + $_.name })
        outputs = @($outputCandidates.Keys | ForEach-Object { if (Test-Path -LiteralPath $_ -PathType Leaf) { $_ } else { 'MISSING: ' + $_ } })
        references = @($references.Keys)
    } | ConvertTo-Json -Depth 10
    return
}

if (Test-Path -LiteralPath $archivePath) { throw "Archive target already exists: $archivePath" }
$assetsPath = Join-Path $archivePath 'ASSETS'
[void][IO.Directory]::CreateDirectory((Join-Path $assetsPath 'INPUTS'))
[void][IO.Directory]::CreateDirectory((Join-Path $assetsPath 'OUTPUTS'))

# --- CHAT_EXPORT.json --------------------------------------------------------
$fingerprintParts = [Collections.Generic.List[string]]::new()
foreach ($message in $messages) { $fingerprintParts.Add(([string]$message.role + [char]0 + [string]$message.content)) }
$fingerprint = Get-Sha256Text -Text ([string]::Join([char]1, $fingerprintParts))

$chat = [ordered]@{
    schema_version = '1.0.0'
    metadata = [ordered]@{
        title = $Title
        normalized_title = $NormalizedTitle
        archive_name = $archiveName
        thread_id = $SessionId
        model_family = 'CLAUDE'
        model_provider = 'anthropic'
        models = $modelList
        source_created_at_utc = [string]$messages[0].timestamp_utc
        start_date_local = $startLocal.ToString('yyyy-MM-dd')
        export_time_utc = $exportUtc.ToString('o')
        export_time_local = Get-LocalIso -UtcValue $exportUtc -TimeZone $timeZone
        timezone = 'Europe/Zurich'
        session_source = $SessionPath
        source_originator = 'claude_code'
        cutoff = [ordered]@{
            inclusive = $true
            source_record_line = $CutoffLine
            message_sequence = $lastMessage.sequence
            timestamp_utc = [string]$lastMessage.timestamp_utc
        }
        exclusions = @(
            'system prompt',
            'system-reminder attachments',
            'internal reasoning (thinking blocks)',
            'tool calls',
            'tool outputs',
            'task notifications',
            'context compaction summaries',
            'sidechains (subagents)',
            'harness records (queue, title, snapshot, mode)'
        )
        notes = @(
            'Phase "commentary" = Claude-Textblock mit nachfolgendem Tool-Aufruf im selben Turn; "final_answer" = letzter Textblock eines Turns.',
            'Phase "interrupt_marker" = vom Client gesetzter, fuer HUMAN sichtbarer Marker; kein von HUMAN getippter Text.',
            'source "queued_command" = HUMAN-Nachricht, waehrend Claude noch arbeitete.'
        )
        statistics = $statistics
        integrity = [ordered]@{
            message_hash_algorithm = 'SHA-256 over UTF-8 message content without BOM'
            transcript_fingerprint_algorithm = 'SHA-256 over role + NUL + content records joined by SOH'
            transcript_fingerprint = $fingerprint
        }
    }
    messages = @($messages)
}
$jsonPath = Join-Path $archivePath 'CHAT_EXPORT.json'
[IO.File]::WriteAllText($jsonPath, ($chat | ConvertTo-Json -Depth 30), [Text.UTF8Encoding]::new($false))

# --- CHAT_EXPORT.md ----------------------------------------------------------
$md = [Text.StringBuilder]::new()
[void]$md.AppendLine("# CHAT EXPORT — $Title")
[void]$md.AppendLine()
[void]$md.AppendLine('## Archivmetadaten')
[void]$md.AppendLine()
[void]$md.AppendLine("- Archivname: $archiveName")
[void]$md.AppendLine("- Session-ID: $SessionId")
[void]$md.AppendLine("- Modellfamilie: CLAUDE ($([string]::Join(', ', $modelList)))")
[void]$md.AppendLine("- Start: $($startLocal.ToString('yyyy-MM-dd'))")
[void]$md.AppendLine("- Export: $(Get-LocalIso -UtcValue $exportUtc -TimeZone $timeZone)")
[void]$md.AppendLine('- Zeitzone: Europe/Zurich')
[void]$md.AppendLine("- Sitzungsquelle: $SessionPath")
[void]$md.AppendLine("- Cutoff: Quellzeile $CutoffLine, Nachricht $($lastMessage.sequence), inklusive")
[void]$md.AppendLine("- Nachrichten: $($statistics.messages_total) (HUMAN: $($statistics.user_messages), davon nachgeschoben: $($statistics.queued_user_messages), Unterbrechungsmarker: $($statistics.interrupt_markers), ASSISTANT commentary: $($statistics.assistant_commentary), ASSISTANT final_answer: $($statistics.assistant_final_answers))")
if ($compactions -gt 0) { [void]$md.AppendLine("- Kontext-Komprimierungen: $compactions (Zusammenfassungen nicht exportiert, Originalnachrichten davor sind enthalten)") }
[void]$md.AppendLine("- Transkript-Fingerprint: $fingerprint")
[void]$md.AppendLine()
[void]$md.AppendLine('JSON ist die maschinenlesbare Ground Truth. Der Text zwischen den jeweiligen BEGIN-/END-Markern ist der unveränderte sichtbare Nachrichtentext.')
[void]$md.AppendLine()
[void]$md.AppendLine('## Nachrichten')
[void]$md.AppendLine()
foreach ($message in $messages) {
    $label = switch ($message.phase) {
        'user' { if ($message.source -eq 'queued_command') { 'HUMAN / queued' } else { 'HUMAN' } }
        'interrupt_marker' { 'HUMAN / interrupt_marker' }
        default { "ASSISTANT / $([string]$message.phase)" }
    }
    $number = '{0:D4}' -f [int]$message.sequence
    [void]$md.AppendLine("### MESSAGE $number — $label")
    [void]$md.AppendLine()
    [void]$md.AppendLine("- Timestamp UTC: $([string]$message.timestamp_utc)")
    [void]$md.AppendLine("- Timestamp Europe/Zurich: $([string]$message.timestamp_local)")
    [void]$md.AppendLine("- SHA-256: $([string]$message.content_sha256)")
    [void]$md.AppendLine("- Zeichen: $(([string]$message.content).Length)")
    [void]$md.AppendLine()
    [void]$md.AppendLine("<!-- MESSAGE_${number}_TEXT_BEGIN -->")
    [void]$md.Append([string]$message.content)
    [void]$md.AppendLine()
    [void]$md.AppendLine("<!-- MESSAGE_${number}_TEXT_END -->")
    [void]$md.AppendLine()
}
$markdownPath = Join-Path $archivePath 'CHAT_EXPORT.md'
[IO.File]::WriteAllText($markdownPath, $md.ToString(), [Text.UTF8Encoding]::new($false))

# --- Assets kopieren ---------------------------------------------------------
function Copy-Asset {
    param([string]$Role, [string]$Source, [string]$Folder, [int]$Number, $Sequences, [hashtable]$Extra = @{})
    $stored = 'ASSETS/{0}/{1:D3}_{2}' -f $Folder, $Number, (Get-SafeLeaf $Source)
    $record = [ordered]@{ role = $Role; original_path = $Source; stored_path = $stored; message_sequences = @($Sequences) }
    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
        $record.status = 'MISSING'; $record.size_bytes = $null; $record.sha256 = $null
    }
    else {
        $destination = Join-Path $archivePath $stored
        Copy-Item -LiteralPath $Source -Destination $destination
        $copied = Get-Item -LiteralPath $destination
        $record.status = 'COPIED'
        $record.size_bytes = $copied.Length
        $record.sha256 = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash.ToLowerInvariant()
    }
    foreach ($key in $Extra.Keys) { $record[$key] = $Extra[$key] }
    return $record
}

$inputRecords = [Collections.Generic.List[object]]::new()
$n = 0
foreach ($key in $inputCandidates.Keys) {
    $n++
    $inputRecords.Add((Copy-Asset 'INPUT' $key 'INPUTS' $n $inputCandidates[$key].sequences))
}
foreach ($image in $imageInputs) {
    $n++
    $stored = 'ASSETS/INPUTS/{0:D3}_{1}' -f $n, $image.name
    $destination = Join-Path $archivePath $stored
    [IO.File]::WriteAllBytes($destination, [Convert]::FromBase64String($image.data))
    $inputRecords.Add([ordered]@{
        role = 'INPUT'; status = 'COPIED'; original_path = "inline image in message $($image.sequence)"; stored_path = $stored
        size_bytes = (Get-Item -LiteralPath $destination).Length
        sha256 = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash.ToLowerInvariant()
        message_sequences = @($image.sequence)
    })
}

$outputRecords = [Collections.Generic.List[object]]::new()
$n = 0
foreach ($key in $outputCandidates.Keys) {
    $n++
    $candidate = $outputCandidates[$key]
    $extra = @{ snapshot_basis = 'Dateistand zum Exportzeitpunkt' }
    if (Test-Path -LiteralPath $key -PathType Leaf) {
        if ((Get-Item -LiteralPath $key).LastWriteTimeUtc -gt $cutoffUtc) {
            $extra.warning = 'MODIFIED_AFTER_CUTOFF: Datei wurde nach dem Cutoff geaendert; Archivstand kann vom Chatstand abweichen.'
        }
    }
    $outputRecords.Add((Copy-Asset 'OUTPUT' $key 'OUTPUTS' $n $candidate.sequences $extra))
}

$referenceRecords = [Collections.Generic.List[object]]::new()
foreach ($key in $references.Keys) {
    $referenceRecords.Add([ordered]@{ status = 'REFERENCE_ONLY'; path = $key; message_sequences = @($references[$key].sequences); note = $references[$key].note })
}
$referenceRecords.Add([ordered]@{
    status = 'REFERENCE_ONLY'; path = $SessionPath; message_sequences = @()
    note = 'Lokale Sitzungsquelle; wegen Systemprompt, Kontext- und Werkzeugdaten nicht als Asset kopiert.'
})

$manifest = [ordered]@{
    schema_version = '1.0.0'
    archive_id = $archiveName
    created_at_utc = $exportUtc.ToString('o')
    created_at_local = Get-LocalIso -UtcValue $exportUtc -TimeZone $timeZone
    transcript = [ordered]@{
        markdown = [ordered]@{
            stored_path = 'CHAT_EXPORT.md'
            size_bytes = (Get-Item -LiteralPath $markdownPath).Length
            sha256 = (Get-FileHash -LiteralPath $markdownPath -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        json = [ordered]@{
            stored_path = 'CHAT_EXPORT.json'
            size_bytes = (Get-Item -LiteralPath $jsonPath).Length
            sha256 = (Get-FileHash -LiteralPath $jsonPath -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        transcript_fingerprint = $fingerprint
    }
    inputs = @($inputRecords)
    outputs = [ordered]@{
        repository_snapshots = @()
        files = @($outputRecords)
        detection = 'Automatisch aus Write/Edit/MultiEdit/NotebookEdit vor dem Cutoff, ergaenzt um -OutputPaths. Nur per Shell erzeugte Dateien sind nicht erfasst.'
    }
    path_history = @()
    references = @($referenceRecords)
    archive_tooling = [ordered]@{
        verifier = 'VERIFY_CHAT_ARCHIVE.ps1'
        builder_source = 'CHAT_EXPORTER/ENGINE/BUILDERS/BUILD_CLAUDE_CHAT_EXPORT.ps1'
        sidebar_prefix = 'X_'
        proposed_sidebar_name = 'X_' + $archiveName
    }
}
$manifestPath = Join-Path $assetsPath 'ASSET_MANIFEST.json'
[IO.File]::WriteAllText($manifestPath, ($manifest | ConvertTo-Json -Depth 40), [Text.UTF8Encoding]::new($false))

# --- Verifikation ------------------------------------------------------------
$verifierDestination = Join-Path $archivePath 'VERIFY_CHAT_ARCHIVE.ps1'
Copy-Item -LiteralPath (Join-Path $projectRoot 'ENGINE\VALIDATION\VERIFY_CHAT_ARCHIVE.ps1') -Destination $verifierDestination
try {
    $null = & $verifierDestination -ArchivePath $archivePath
}
catch {
    throw "EXPORT_GATE_FAIL: Verifikation fehlgeschlagen. Archiv bleibt zur Diagnose erhalten: $archivePath. VERIFY_REPORT.json lesen, Ursache beheben und den Export ab PRECHECK neu starten. $($_.Exception.Message)"
}
$report = Get-Content -Raw -LiteralPath (Join-Path $archivePath 'VERIFY_REPORT.json') | ConvertFrom-Json
if ([string]$report.result -ne 'PASS') { throw "EXPORT_GATE_FAIL: Unerwartetes Ergebnis '$($report.result)'. Ab PRECHECK neu starten." }

function Get-ByteSum {
    param($Records)
    $sum = [int64]0
    foreach ($record in $Records) { if ($record.status -eq 'COPIED') { $sum += [int64]$record.size_bytes } }
    return $sum
}

[ordered]@{
    gate = 'FINAL'
    result = 'PASS'
    thread_id = $SessionId
    archive_path = $archivePath
    archive_name = $archiveName
    proposed_sidebar_name = 'X_' + $archiveName
    statistics = $statistics
    inputs_copied = @($inputRecords | Where-Object { $_.status -eq 'COPIED' }).Count
    input_bytes = Get-ByteSum $inputRecords
    outputs_copied = @($outputRecords | Where-Object { $_.status -eq 'COPIED' }).Count
    output_bytes = Get-ByteSum $outputRecords
    outputs_modified_after_cutoff = @($outputRecords | Where-Object { $_.warning } | ForEach-Object { $_.original_path })
    missing = @($inputRecords + $outputRecords | Where-Object { $_.status -eq 'MISSING' } | ForEach-Object { $_.original_path })
    references = $referenceRecords.Count
    verification = $report.result
    messages_checked = $report.messages_checked
    copied_assets_checked = $report.copied_assets_checked
    failures = @($report.failures)
    verification_report = Join-Path $archivePath 'VERIFY_REPORT.json'
} | ConvertTo-Json -Depth 10
