<#
.SYNOPSIS
Gemeinsamer Einstieg fuer PREFLIGHT CHAT EXPORTER und Archivwerkzeuge.

.DESCRIPTION
Ohne Modus oder mit einem frueheren Archivmodus wird PREFLIGHT angezeigt.
Fuer einen Builderlauf uebergibt PREFLIGHT die HUMAN-Freigabe mit Zielordner.
Verify, Test und ValidateLayout sind separate Wartungsbefehle.
#>
[CmdletBinding()]
param(
    [ValidateSet('Preflight', 'CodexArchive', 'CodexRaw', 'CodexOrchestratedArchive', 'ClaudeArchive', 'Verify', 'Test', 'ValidateLayout')]
    [string]$Mode = 'Preflight',
    [ValidateSet('CodexArchive', 'CodexRaw', 'CodexOrchestratedArchive', 'ClaudeArchive')]
    [string]$ExportMode,
    [string]$Approval,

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

$archiveModes = @('CodexArchive', 'CodexRaw', 'CodexOrchestratedArchive', 'ClaudeArchive')
if ($Mode -in $archiveModes -or ($Mode -eq 'Preflight' -and -not $Approval)) {
    [ordered]@{
        gate = 'PREFLIGHT'
        result = 'ACTION_REQUIRED'
        trigger = 'PREFLIGHT CHAT EXPORTER'
        instructions = Join-Path $PSScriptRoot 'ENGINE\SPECS\PREFLIGHT_CHAT_EXPORTER.md'
        approval = 'OK – Zielordner: <vollständiger Pfad>'
    } | ConvertTo-Json
    return
}

$dispatchMode = $Mode
if ($Mode -eq 'Preflight') {
    if (-not $ExportMode) { throw 'PREFLIGHT_APPROVAL_REQUIRED: -ExportMode fehlt.' }
    if ($Approval -notmatch '\AOK\s*[-–—]\s*Zielordner:[ \t]*(?<destination>[^\r\n]+)\z') {
        throw 'PREFLIGHT_APPROVAL_REQUIRED: Erwartet wird OK – Zielordner: <vollständiger Pfad>.'
    }
    $approvedPath = $Matches.destination.Trim().Trim('"')
    if (-not [IO.Path]::IsPathFullyQualified($approvedPath)) {
        throw 'PREFLIGHT_APPROVAL_REQUIRED: Der Zielordner muss ein vollständiger Dateisystempfad sein.'
    }
    if ($PSBoundParameters.ContainsKey('Destination') -or $PSBoundParameters.ContainsKey('TargetBase')) {
        throw 'PREFLIGHT_APPROVAL_REQUIRED: Das Exportziel stammt ausschliesslich aus der Freigabe.'
    }
    $approvedPath = [IO.Path]::GetFullPath($approvedPath)
    $dispatchMode = $ExportMode
}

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

switch ($dispatchMode) {
    { $_ -in @('CodexArchive', 'CodexRaw', 'CodexOrchestratedArchive') } {
        $builder = Join-Path $PSScriptRoot 'ENGINE\BUILDERS\BUILD_CODEX_CHAT_EXPORT.ps1'
        if (-not (Test-Path -LiteralPath $builder -PathType Leaf)) {
            throw "Codex-Archiv-Builder fehlt: $builder"
        }

        $arguments = @{ Destination = $approvedPath }
        foreach ($name in @('Source', 'Title', 'CutoffTimestampUtc', 'CutoffSourceId')) {
            if ($PSBoundParameters.ContainsKey($name)) { $arguments[$name] = $PSBoundParameters[$name] }
        }
        if ($CodexInputPaths.Count -gt 0) { $arguments.InputPaths = $CodexInputPaths }
        if ($CodexOutputPaths.Count -gt 0) { $arguments.OutputPaths = $CodexOutputPaths }
        if ($IncludeInternal) { $arguments.IncludeInternal = $true }
        if ($dispatchMode -eq 'CodexOrchestratedArchive') { $arguments.ConversationMode = 'Orchestrated' }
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

        $arguments = @{ TargetBase = $approvedPath }
        foreach ($name in @(
            'SessionId', 'SessionPath', 'Title', 'NormalizedTitle',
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
