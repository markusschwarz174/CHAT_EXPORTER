[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'BUILDERS/EXPORT_NAMES.ps1')

$examples = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'GOLDEN_EXPORT_TITLES.json') -Raw -Encoding UTF8 | ConvertFrom-Json
foreach ($example in $examples) {
    $actual = ConvertTo-NormalizedName -Text $example.reference_title
    if ($actual -cne $example.expected) {
        throw "$($example.id): erwartet '$($example.expected)', erhalten '$actual'."
    }
}

$edgeCases = @(
    @{ title = 'X_CDX_PC_Größe prüfen_GPT261001_EXP261002_1200_R02'; expected = 'GROESSE_PRUEFEN' },
    @{ title = 'UNK_⚠️_CDX_SCH_Öffnen'; expected = 'OEFFNEN' },
    @{ title = "Gro$([char]0x0308)sse"; expected = 'GROESSE' },
    @{ title = 'C:\Test/Ordner:*?'; expected = 'C_TEST_ORDNER' },
    @{ title = '—'; expected = 'UNTITLED_CHAT' },
    @{ title = 'A' * 79 + ' BCD'; expected = 'A' * 79 },
    @{ title = 'X- und Y-Achsen'; expected = 'X_UND_Y_ACHSEN' }
)
foreach ($case in $edgeCases) {
    $actual = ConvertTo-NormalizedName -Text $case.title
    if ($actual -cne $case.expected) {
        throw "Formatfall '$($case.title)': erwartet '$($case.expected)', erhalten '$actual'."
    }
}
Write-Output "CHAT_EXPORTER export titles: PASS ($(@($examples).Count) Golden Examples, $($edgeCases.Count) Formatfälle)"
