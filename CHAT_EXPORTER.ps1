<#
.SYNOPSIS
Gemeinsamer Einstiegspunkt fuer das kanonische Projekt CHAT_EXPORTER.

.DESCRIPTION
Verdrahtet die beiden Exportpfade mit einem verpflichtenden Abschluss-Gate:

  CodexArchive  Direkte lokale Codex-JSONL finden, Archiv erzeugen und
                automatisch verifizieren. CodexRaw bleibt als Alias erhalten.
  CodexOrchestratedArchive
                Orchestrator-erstellte Codex-Arbeitschats mit eigener
                Delegationsprovenienz exportieren und verifizieren.
  ClaudeArchive Selbsttragendes Claude-Archiv mit Assets und Pruefbericht bauen.
  Verify        Ein selbsttragendes CHAT_EXPORT-Archiv pruefen.
  Test          Syntax-, Layout- und Regressionstests ausfuehren.
  ValidateLayout Projektstruktur und Root-Sauberkeit pruefen.

.EXAMPLE
.\CHAT_EXPORTER.ps1 -Mode CodexArchive -Source AKTUELL -Destination 'D:\ARCHIVE' -Title 'Mein Chat'

.EXAMPLE
.\CHAT_EXPORTER.ps1 -Mode ClaudeArchive -SessionId '<ID>' -TargetBase 'D:\ARCHIVE'

.EXAMPLE
.\CHAT_EXPORTER.ps1 -Mode Verify -ArchivePath 'D:\ARCHIVE\MEIN_EXPORT'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('CodexArchive', 'CodexRaw', 'CodexOrchestratedArchive', 'ClaudeArchive', 'Verify', 'Test', 'ValidateLayout')]
    [string]$Mode,

    # CodexRaw
    [string]$Source,
    [string]$Destination,
    [string]$Title,
    [string]$CutoffTimestampUtc,
    [string]$CutoffSourceId,
    [switch]$IncludeInternal,
    [string[]]$CodexInputPaths = @(),
    [string[]]$CodexOutputPaths = @(),

    # ClaudeArchive
    [string]$SessionId,
    [string]$SessionPath,
    [string]$TargetBase,
    [string]$NormalizedTitle,
    [int]$CutoffLine,
    [int]$ExpectedMessages,
    [string[]]$InputPaths = @(),
    [string[]]$OutputPaths = @(),
    [string[]]$IgnorePaths = @(),
    [switch]$DryRun,

    # Verify
    [string]$ArchivePath,
    [string]$ReportPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$layoutValidator = Join-Path $PSScriptRoot 'ENGINE\VALIDATION\VALIDATE_PROJECT_LAYOUT.ps1'
$workfileCleanup = Join-Path $PSScriptRoot 'ENGINE\VALIDATION\CLEANUP_BUILDER_WORKFILES.ps1'

foreach ($requiredTool in @($layoutValidator, $workfileCleanup)) {
    if (-not (Test-Path -LiteralPath $requiredTool -PathType Leaf)) {
        throw "Projekt-Hygienewerkzeug fehlt: $requiredTool"
    }
}

# Jeder operative Lauf beginnt mit einem sauberen Projektlayout. Dadurch
# koennen Builder keine Arbeitsdateien unbemerkt im Root liegen lassen.
if ($Mode -ne 'ValidateLayout') {
    $null = & $workfileCleanup -ProjectRoot $PSScriptRoot
    $null = & $layoutValidator -ProjectRoot $PSScriptRoot
}

switch ($Mode) {
    { $_ -in @('CodexArchive', 'CodexRaw', 'CodexOrchestratedArchive') } {
        $builder = Join-Path $PSScriptRoot 'ENGINE\BUILDERS\BUILD_CODEX_CHAT_EXPORT.ps1'
        if (-not (Test-Path -LiteralPath $builder -PathType Leaf)) {
            throw "Codex-Archiv-Builder fehlt: $builder"
        }

        $arguments = @{}
        foreach ($name in @('Source', 'Destination', 'Title', 'CutoffTimestampUtc', 'CutoffSourceId')) {
            if ($PSBoundParameters.ContainsKey($name)) { $arguments[$name] = $PSBoundParameters[$name] }
        }
        if ($CodexInputPaths.Count -gt 0) { $arguments.InputPaths = $CodexInputPaths }
        if ($CodexOutputPaths.Count -gt 0) { $arguments.OutputPaths = $CodexOutputPaths }
        if ($IncludeInternal) { $arguments.IncludeInternal = $true }
        if ($Mode -eq 'CodexOrchestratedArchive') { $arguments.ConversationMode = 'Orchestrated' }
        if ($DryRun) { $arguments.DryRun = $true }
        $result = & $builder @arguments
        $null = & $workfileCleanup -ProjectRoot $PSScriptRoot
        $null = & $layoutValidator -ProjectRoot $PSScriptRoot
        $result
        break
    }

    'ClaudeArchive' {
        $builder = Join-Path $PSScriptRoot 'ENGINE\BUILDERS\BUILD_CLAUDE_CHAT_EXPORT.ps1'
        if (-not (Test-Path -LiteralPath $builder -PathType Leaf)) {
            throw "Claude-Archiv-Builder fehlt: $builder"
        }

        $arguments = @{}
        foreach ($name in @(
            'SessionId', 'SessionPath', 'TargetBase', 'Title', 'NormalizedTitle',
            'CutoffLine', 'ExpectedMessages', 'InputPaths', 'OutputPaths', 'IgnorePaths'
        )) {
            if ($PSBoundParameters.ContainsKey($name)) { $arguments[$name] = $PSBoundParameters[$name] }
        }
        if ($DryRun) { $arguments.DryRun = $true }
        $result = & $builder @arguments
        $null = & $workfileCleanup -ProjectRoot $PSScriptRoot
        $null = & $layoutValidator -ProjectRoot $PSScriptRoot
        $result
        break
    }

    'Verify' {
        if (-not $ArchivePath) { throw '-ArchivePath ist fuer -Mode Verify erforderlich.' }
        $verifier = Join-Path $PSScriptRoot 'ENGINE\VALIDATION\VERIFY_CHAT_ARCHIVE.ps1'
        $arguments = @{ ArchivePath = $ArchivePath }
        if ($PSBoundParameters.ContainsKey('ReportPath')) { $arguments.ReportPath = $ReportPath }
        & $verifier @arguments
        break
    }

    'Test' {
        & (Join-Path $PSScriptRoot 'ENGINE\TESTS\TEST_CHAT_EXPORTER.ps1')
        break
    }

    'ValidateLayout' {
        & $layoutValidator -ProjectRoot $PSScriptRoot
        break
    }
}
