[CmdletBinding()]
param(
    # Ordner des Mutterarchivs (enthaelt CHAT_EXPORT.json).
    [Parameter(Mandatory = $true)]
    [string]$MotherPath,

    # Uebernommene Nachrichten, z. B. "1-8,16-19,39-45".
    [Parameter(Mandatory = $true)]
    [string]$Sequences,

    # Kurzname des Zielprojekts, wird an den Archivnamen gehaengt.
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[A-Z0-9_]+$')]
    [string]$Project,

    # Ordner, in dem das Kind angelegt wird.
    [Parameter(Mandatory = $true)]
    [string]$TargetParent,

    # Warum diese Nachrichten ins Kind gehoeren.
    [Parameter(Mandatory = $true)]
    [string]$Selection,

    # Nachrichten, die beide Projekte betreffen. Gleiche Schreibweise wie -Sequences.
    [string]$Shared = ''
)

<#
Erzeugt ein KIND aus einem geprueften Chat-Export (MUTTER).
Das Kind ist ein Auszug, kein Archiv: nur die gewaehlten Nachrichten, ohne ASSETS.
Jede Nachricht bleibt wortgleich und behaelt ihren SHA-256 aus der Mutter.
Pruefen mit ENGINE/VALIDATION/VERIFY_CHAT_EXCERPT.ps1.
Regel: FINANCER PINWALL FIN-PIN-261205-002 (HOLD).
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function ConvertTo-SequenceList {
    param([string]$Text)
    $list = [Collections.Generic.SortedSet[int]]::new()
    foreach ($part in ($Text -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
        if ($part -match '^(\d+)-(\d+)$') {
            $from = [int]$Matches[1]; $to = [int]$Matches[2]
            if ($to -lt $from) { throw "Bereich rueckwaerts: $part" }
            foreach ($n in $from..$to) { [void]$list.Add($n) }
        }
        elseif ($part -match '^\d+$') { [void]$list.Add([int]$part) }
        else { throw "Unbekannte Angabe: $part" }
    }
    return @($list)
}

$motherJsonPath = Join-Path $MotherPath 'CHAT_EXPORT.json'
if (-not (Test-Path -LiteralPath $motherJsonPath)) { throw "Keine CHAT_EXPORT.json in $MotherPath" }
$mother = Get-Content -LiteralPath $motherJsonPath -Raw -Encoding utf8 | ConvertFrom-Json -Depth 100 -DateKind String
$meta = $mother.metadata

$wanted = ConvertTo-SequenceList $Sequences
# Eigener Name: PowerShell unterscheidet nicht zwischen $shared und dem String-Parameter $Shared.
$sharedList = @(if ($Shared) { ConvertTo-SequenceList $Shared })
$bySeq = @{}
foreach ($m in $mother.messages) { $bySeq[[int]$m.sequence] = $m }
$missing = @($wanted | Where-Object { -not $bySeq.ContainsKey($_) })
if ($missing.Count) { throw "Nachrichten fehlen in der Mutter: $($missing -join ', ')" }
$notInChild = @($sharedList | Where-Object { $_ -notin $wanted })
if ($notInChild.Count) { throw "Gemeinsame Nachrichten nicht im Kind: $($notInChild -join ', ')" }

$childName = "$($meta.archive_name)_AUSZUG_$Project"
$childPath = Join-Path $TargetParent $childName
if (Test-Path -LiteralPath $childPath) { throw "Ziel existiert schon: $childPath" }
New-Item -ItemType Directory -Path $childPath | Out-Null

$now = [DateTimeOffset]::Now
$messages = @($wanted | ForEach-Object { $bySeq[$_] })
$excerpt = [ordered]@{
    schema_version = '1.0.0'
    type           = 'CHAT_EXCERPT'
    note           = 'Auszug, kein Archiv. Nachrichten wortgleich aus der Mutter, mit deren SHA-256. Pruefen mit CHAT_EXPORTER/ENGINE/VALIDATION/VERIFY_CHAT_EXCERPT.ps1.'
    created_at_local = $now.ToString('yyyy-MM-ddTHH:mm:sszzz')
    mother         = [ordered]@{
        archive_name           = [string]$meta.archive_name
        title                  = [string]$meta.title
        thread_id              = [string]$meta.thread_id
        transcript_fingerprint = [string]$meta.integrity.transcript_fingerprint
        chat_export_json_sha256 = (Get-FileHash -LiteralPath $motherJsonPath -Algorithm SHA256).Hash.ToLowerInvariant()
        messages_total         = @($mother.messages).Count
        location_at_creation   = (Resolve-Path -LiteralPath $MotherPath).Path
        locate_by              = 'archive_name'
    }
    child          = [ordered]@{
        project           = $Project
        sequences_spec    = $Sequences
        sequences         = $wanted
        shared_sequences  = $sharedList
        selection         = $Selection
        messages_total    = $messages.Count
    }
    messages       = $messages
}
$utf8 = [Text.UTF8Encoding]::new($false)
[IO.File]::WriteAllText((Join-Path $childPath 'AUSZUG.json'), ($excerpt | ConvertTo-Json -Depth 20), $utf8)

$md = [Text.StringBuilder]::new()
[void]$md.AppendLine("# CHAT AUSZUG - $($meta.title) - $Project")
[void]$md.AppendLine()
[void]$md.AppendLine('Dies ist ein Auszug (KIND), kein Archiv. Die Nachrichten sind wortgleich aus der Mutter uebernommen.')
[void]$md.AppendLine('AUSZUG.json ist die maschinenlesbare Grundlage.')
[void]$md.AppendLine()
[void]$md.AppendLine('## Mutter')
[void]$md.AppendLine()
[void]$md.AppendLine("- Archivname: $($meta.archive_name)")
[void]$md.AppendLine("- Session-ID: $($meta.thread_id)")
[void]$md.AppendLine("- Transkript-Fingerprint: $($meta.integrity.transcript_fingerprint)")
[void]$md.AppendLine("- SHA-256 CHAT_EXPORT.json: $($excerpt.mother.chat_export_json_sha256)")
[void]$md.AppendLine("- Ort beim Erstellen: $($excerpt.mother.location_at_creation)")
[void]$md.AppendLine('- Gefunden wird die Mutter ueber den Archivnamen, nicht ueber den Ort.')
[void]$md.AppendLine()
[void]$md.AppendLine('## Auswahl')
[void]$md.AppendLine()
[void]$md.AppendLine("- Projekt: $Project")
[void]$md.AppendLine("- Nachrichten: $Sequences ($($messages.Count) von $(@($mother.messages).Count))")
if ($sharedList.Count) { [void]$md.AppendLine("- Betreffen beide Projekte: $($sharedList -join ', ')") }
[void]$md.AppendLine("- Begruendung: $Selection")
[void]$md.AppendLine()
[void]$md.AppendLine('## Nachrichten')
foreach ($m in $messages) {
    $id = '{0:D4}' -f [int]$m.sequence
    [void]$md.AppendLine()
    [void]$md.AppendLine("### MESSAGE $id - $(([string]$m.role).ToUpperInvariant()) / $($m.phase)")
    [void]$md.AppendLine()
    [void]$md.AppendLine("- Timestamp Europe/Zurich: $($m.timestamp_local)")
    [void]$md.AppendLine("- SHA-256: $($m.content_sha256)")
    [void]$md.AppendLine()
    [void]$md.AppendLine("<!-- MESSAGE_${id}_TEXT_BEGIN -->")
    [void]$md.AppendLine([string]$m.content)
    [void]$md.AppendLine("<!-- MESSAGE_${id}_TEXT_END -->")
}
[IO.File]::WriteAllText((Join-Path $childPath 'AUSZUG.md'), $md.ToString(), $utf8)

Write-Output $childPath
