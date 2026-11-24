# CHAT_EXPORTER 2.2.0

`CHAT_EXPORTER` erzeugt lokale, selbsttragende und automatisch verifizierte
Chatarchive. Der Erfolg ist maschinenlesbar: Nur `gate = FINAL` zusammen mit
`result = PASS` schliesst einen Export ab.

Vor der Nutzung lesen AI-Agenten `AGENTS.md` beziehungsweise `CLAUDE.md` und
danach `ENGINE/SPECS/EXPORT_GATE.md`.

## Exportauftrag im Chat

> Exportiere diesen Chat mit ChatExporter.

Die AI wählt einen inhaltlichen Titel und prüft die Namensvorschau. Nach PASS
benennt sie den bestätigten Chat mit dem offiziellen App-Werkzeug automatisch
um, wenn das Werkzeug verfügbar ist. Für die Sidebar genügt danach die separate
Antwort **OK EXPORTED**. Details und optionale Angaben stehen in der
[Vorlage](ENGINE/SPECS/EXPORT_WORKFLOW.md). Für lokale Exporte ist PowerShell 7 unter
Windows vorgesehen.

## Gemeinsamer Einstieg

```powershell
pwsh -NoProfile -File .\CHAT_EXPORTER.ps1 -Mode <MODUS> [Parameter]
```

| Modus | Zweck | Verifikation |
|---|---|---|
| `CodexArchive` | Codex-Session als selbsttragendes Archiv exportieren | automatisch, verpflichtend |
| `CodexRaw` | kompatibler Alias fuer `CodexArchive` | automatisch, verpflichtend |
| `CodexOrchestratedArchive` | Orchestrator-erstellten Codex-Arbeitschat mit Delegationsprovenienz exportieren | automatisch, verpflichtend |
| `ClaudeArchive` | Claude-Session samt Assets archivieren | automatisch, verpflichtend |
| `Verify` | bestehendes Archiv erneut pruefen | explizite Nachkontrolle |
| `Test` | Regressionen und Gate-Smoketest ausfuehren | inklusive FAIL-Neustart |
| `ValidateLayout` | Root und Pflichtordner kontrollieren | sofortiger PASS/FAIL |

## Projektstruktur

```text
CHAT_EXPORTER/
├── EXPORTER_ANTHROPIC/     Anleitung für Claude Code
├── EXPORTER_OPENAI/        lokale Codex-Engine und Rohformat
│   └── ORCHESTRATED_CHAT/  Opt-in-Modus fuer delegierte Arbeitschats
├── EXPORTER_OPENAI_CLOUD/  portables ChatGPT-Paket und Startprompt
├── ENGINE/
│   ├── BUILDERS/          Archiv-Builder für Codex und Claude
│   ├── SPECS/             Regeln, Startprompts und Anleitungen
│   ├── TESTS/             Regressionstests und Golden Examples
│   ├── VALIDATION/        Archivprüfung und Layout-Kontrolle
│   └── OUTPUT/            lokale Exporte und Logs, bei Bedarf erzeugt
├── 90_Papierkorb/         lokale Quarantäne für Arbeitsreste, optional
└── 99_ARCHIVE/            private Altstände, optional
```

Lokale Ausgaben, die Quarantäne und Altarchive sind in der öffentlichen
Fassung von Git ausgeschlossen. `90_Papierkorb` dient der Wiederherstellung
von automatisch weggeräumten Arbeitsresten.

## Codex: PRECHECK und Export

Zuerst die Vorschau ausfuehren:

```powershell
.\CHAT_EXPORTER.ps1 -Mode CodexArchive `
  -Source AKTUELL `
  -Title 'Aussagekraeftiger Chattitel' `
  -DryRun
```

Danach mit einem bewusst gewaehlten Titel final exportieren:

```powershell
.\CHAT_EXPORTER.ps1 -Mode CodexArchive `
  -Source AKTUELL `
  -Title 'Aussagekraeftiger Chattitel' `
  -CutoffTimestampUtc '<suggested_cutoff_at_utc>' `
  -CutoffSourceId '<suggested_cutoff_source_id>' `
  -CodexInputPaths 'C:\PFAD\INPUT.ext' `
  -CodexOutputPaths 'C:\PFAD\OUTPUT_ORDNER'
```

Ohne `-Destination` landen Archive unter `ENGINE/OUTPUT/EXPORTS/`.
`95_CHATS_EXPORTED/` ist als optionales explizites Ziel im Root zugelassen.
`-Title` ist beim finalen Codex-Export verpflichtend. Fehlende deklarierte
Inputs oder Outputs erzeugen `FAIL`. Bei Erfolg enthaelt die letzte JSON-Ausgabe
den kopierbaren Wert `proposed_sidebar_name`.

Fuer einen mit dem Codex-Orchestrator erzeugten `agent_created_thread` wird
stattdessen `-Mode CodexOrchestratedArchive` verwendet. Der Modus archiviert
`create_thread`- und `send_message_to_thread`-Lieferungen mit der eigenen Rolle
`orchestrator`; er etikettiert sie nicht als direkte HUMAN-Nachrichten. Details
stehen unter [ORCHESTRATED_CHAT](EXPORTER_OPENAI/ORCHESTRATED_CHAT/README.md).

## Claude: PRECHECK und Export

```powershell
.\CHAT_EXPORTER.ps1 -Mode ClaudeArchive -SessionId <ID> -DryRun
.\CHAT_EXPORTER.ps1 -Mode ClaudeArchive -SessionId <ID>
```

Details, Unterschiede zu GPT und bekannte Probleme stehen in `EXPORTER_ANTHROPIC/`.

## ChatGPT-Cloud-Paket

Für ChatGPT stehen das Cloud-ZIP und der
[Startprompt](EXPORTER_OPENAI_CLOUD/STARTPROMPT_CHAT_EXPORTER_CLOUD.md) bereit.
Beim direkten Aufruf des enthaltenen Python-Skripts kann `--title-override`
einen inhaltlichen Exporttitel setzen. Python braucht IANA-Zeitzonendaten für
`Europe/Zurich`. Fehlen sie unter Windows, installiere für die Python-Umgebung
des Skripts das Paket `tzdata`.

## Ergebnisstruktur

```text
<TITEL>_GPT<STARTDATUM>_EXP<EXPORTDATUM>_<HHMM>/
├── CHAT_EXPORT.json
├── CHAT_EXPORT.md
├── SOURCE_CODEX.jsonl
├── ASSETS/
│   ├── INPUTS/
│   ├── OUTPUTS/
│   └── ASSET_MANIFEST.json
├── VERIFY_CHAT_ARCHIVE.ps1
└── VERIFY_REPORT.json
```

Die Rohquelle kann interne Anweisungen, Werkzeugaufrufe, lokale Pfade oder
sensible Inhalte enthalten. Die normalisierten Chatfassungen enthalten
standardmaessig nur HUMAN- und ASSISTANT-Nachrichten.

## Gate-Verhalten

Der finale Export ruft den Verifier selbst auf. Bei `FAIL` bleibt das fehlerhafte
Archiv zur Diagnose bestehen, der Prozess endet mit Fehler und verlangt einen
Neustart ab PRECHECK. Ein `X_`-Namensvorschlag wird ausschliesslich nach `PASS`
ausgegeben. Details stehen in `ENGINE/SPECS/EXPORT_GATE.md`.

Vor und nach jedem Builderlauf verschiebt das Cleanup bekannte Root-Arbeitsreste
nach `90_Papierkorb/AUTO_CLEANUP/` und falsch im Root erzeugte Chatarchive nach
`ENGINE/OUTPUT/EXPORTS/`. Anschliessend blockiert die Layout-Validierung jede
weitere unerlaubte Root-Datei oder jeden unerlaubten Root-Ordner.

## Tests

```powershell
.\CHAT_EXPORTER.ps1 -Mode Test
```

Der Test deckt Einzeldateien, fragmentierte Sessions, einen kontaminierten
Mehrfach-Rollout sowie den Zyklus `PASS -> absichtliche Korruption -> FAIL ->
Neustart -> PASS` ab. Die [Golden Examples](ENGINE/TESTS/GOLDEN_EXPORT_TITLES.json)
prüfen zusätzlich die gemeinsame Namensnormalisierung.
