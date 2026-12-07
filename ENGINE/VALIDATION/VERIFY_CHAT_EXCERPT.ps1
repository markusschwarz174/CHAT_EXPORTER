[CmdletBinding()]
param(
    # Ordner des Kindes (enthaelt AUSZUG.json und AUSZUG.md).
    [Parameter(Mandatory = $true)]
    [string]$ExcerptPath,

    # Ordner der Mutter. Ohne Angabe wird die Mutter ueber ihren Archivnamen
    # unter -SearchRoot gesucht.
    [string]$MotherPath,

    # Wo die Mutter gesucht wird, wenn -MotherPath fehlt.
    [string[]]$SearchRoot = @()
)

<#
Prueft ein KIND gegen seine MUTTER:
- Die Mutter ist unversehrt: Fingerprint aus ihren Nachrichten neu berechnet.
- Jede Nachricht im Kind steht wortgleich in der Mutter, mit gleicher Rolle,
  Zeit und gleichem SHA-256.
- AUSZUG.md zeigt jede Nachricht unveraendert zwischen ihren Markern.
Ausgabe: PASS oder FAIL mit Gruenden. Exit-Code 0 bei PASS, 1 bei FAIL.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-Sha256Text {
    param([AllowEmptyString()][string]$Text)
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($Text)
    return ([BitConverter]::ToString([Security.Cryptography.SHA256]::HashData($bytes))).Replace('-', '').ToLowerInvariant()
}

$failures = [Collections.Generic.List[string]]::new()
$excerpt = Get-Content -LiteralPath (Join-Path $ExcerptPath 'AUSZUG.json') -Raw -Encoding utf8 | ConvertFrom-Json -Depth 100 -DateKind String
if ($excerpt.type -ne 'CHAT_EXCERPT') { throw 'AUSZUG.json ist kein CHAT_EXCERPT.' }
$name = [string]$excerpt.mother.archive_name

if (-not $MotherPath) {
    $hits = @(foreach ($root in $SearchRoot) {
        Get-ChildItem -LiteralPath $root -Directory -Recurse -Depth 3 -Filter $name -ErrorAction SilentlyContinue |
            Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'CHAT_EXPORT.json') }
    })
    if ($hits.Count -ne 1) { throw "Mutter $name gefunden: $($hits.Count) Mal. Gib -MotherPath an." }
    $MotherPath = $hits[0].FullName
}
$motherJson = Join-Path $MotherPath 'CHAT_EXPORT.json'
$mother = Get-Content -LiteralPath $motherJson -Raw -Encoding utf8 | ConvertFrom-Json -Depth 100 -DateKind String

if ([string]$mother.metadata.archive_name -ne $name) { $failures.Add("MOTHER_NAME: erwartet $name, gefunden $($mother.metadata.archive_name)") }
$jsonHash = (Get-FileHash -LiteralPath $motherJson -Algorithm SHA256).Hash.ToLowerInvariant()
if ($jsonHash -ne [string]$excerpt.mother.chat_export_json_sha256) { $failures.Add('MOTHER_JSON_HASH: CHAT_EXPORT.json der Mutter hat sich geaendert') }
$parts = foreach ($m in $mother.messages) { [string]$m.role + [char]0 + [string]$m.content }
$fingerprint = Get-Sha256Text ([string]::Join([char]1, @($parts)))
if ($fingerprint -ne [string]$mother.metadata.integrity.transcript_fingerprint) { $failures.Add('MOTHER_FINGERPRINT: Mutter-Transkript passt nicht zu ihrem Fingerprint') }
if ($fingerprint -ne [string]$excerpt.mother.transcript_fingerprint) { $failures.Add('MOTHER_FINGERPRINT_REF: Kind verweist auf einen anderen Fingerprint') }

$bySeq = @{}
foreach ($m in $mother.messages) { $bySeq[[int]$m.sequence] = $m }
$md = Get-Content -LiteralPath (Join-Path $ExcerptPath 'AUSZUG.md') -Raw -Encoding utf8
$listed = @($excerpt.child.sequences | ForEach-Object { [int]$_ })
$seen = @($excerpt.messages | ForEach-Object { [int]$_.sequence })
if (($listed -join ',') -ne ($seen -join ',')) { $failures.Add('CHILD_LIST: Nachrichtenliste und enthaltene Nachrichten weichen ab') }

foreach ($c in $excerpt.messages) {
    $seq = [int]$c.sequence
    if (-not $bySeq.ContainsKey($seq)) { $failures.Add("MSG_${seq}: fehlt in der Mutter"); continue }
    $m = $bySeq[$seq]
    foreach ($field in 'role', 'phase', 'timestamp_utc', 'content', 'content_sha256') {
        if ([string]$c.$field -cne [string]$m.$field) { $failures.Add("MSG_${seq}: Feld $field weicht von der Mutter ab") }
    }
    if ((Get-Sha256Text ([string]$c.content)) -ne [string]$m.content_sha256) { $failures.Add("MSG_${seq}: Inhalt passt nicht zum SHA-256 der Mutter") }
    $id = '{0:D4}' -f $seq
    $begin = "<!-- MESSAGE_${id}_TEXT_BEGIN -->"; $end = "<!-- MESSAGE_${id}_TEXT_END -->"
    $i = $md.IndexOf($begin); $j = $md.IndexOf($end)
    if ($i -lt 0 -or $j -lt $i) { $failures.Add("MSG_${seq}: Marker fehlen in AUSZUG.md"); continue }
    $text = $md.Substring($i + $begin.Length, $j - $i - $begin.Length) -replace '^\r?\n', '' -replace '\r?\n$', ''
    if (($text -replace "`r`n", "`n") -cne (([string]$m.content) -replace "`r`n", "`n")) { $failures.Add("MSG_${seq}: Text in AUSZUG.md weicht ab") }
}

$result = if ($failures.Count) { 'FAIL' } else { 'PASS' }
[pscustomobject]@{
    result           = $result
    excerpt          = (Resolve-Path -LiteralPath $ExcerptPath).Path
    mother           = (Resolve-Path -LiteralPath $MotherPath).Path
    messages_checked = @($excerpt.messages).Count
    failures         = @($failures)
} | ConvertTo-Json -Depth 5
if ($failures.Count) { exit 1 }
