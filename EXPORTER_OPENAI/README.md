# LOCAL_SESSION_EXPORTER

Der Exporter sichert lokale Codex-Sessions ohne Browser, Freigabelink oder zusätzliche Python-Pakete.

Orchestrator-erstellte `agent_created_thread`-Sessions werden nicht implizit
akzeptiert. Fuer sie gilt der gemeinsame Modus `CodexOrchestratedArchive`; die
Provenienzregeln stehen in [ORCHESTRATED_CHAT](ORCHESTRATED_CHAT/README.md).

## Ergebnis

Für jeden Export entsteht ein unveränderlicher Ordner nach der bestehenden RESOGENA-Konvention:

```text
<TITEL>_CODEX<STARTDATUM>_EXP<EXPORTDATUM>/
├── CHAT.json
├── CHAT.md
└── SOURCE_CODEX.jsonl
```

- `CHAT.json`: normalisierte Maschinenfassung gemäß `CHAT_EXPORT_SCHEMA.json`
- `CHAT.md`: kompakte Lesefassung
- `SOURCE_CODEX.jsonl`: bytegetreue Kopie eines einzelnen lokalen Codex-Transkripts
  oder bei fragmentierten Sessions eine deterministische, zeilengetreu zusammengeführte
  Quelle. Die Ursprungsfragmente werden dabei nicht verändert; identische JSONL-Zeilen
  werden einmal übernommen.
- `LOCAL_SESSION_EXPORT_LOG.jsonl`: append-only Exportjournal neben dem Script

Vorhandene Exportordner werden nicht überschrieben. Ein erneuter Export am selben Tag erhält `_R02`, `_R03` usw.

## Dialogbetrieb

```powershell
pwsh -NoProfile -File .\LOCAL_SESSION_EXPORTER.ps1
```

Der Exporter stellt genau zwei Hauptfragen:

1. `Was soll exportiert werden?`
   - `AKTUELL`
   - eine Codex-Session-ID
   - ein vollständiger Pfad zu einer `rollout-*.jsonl`
2. `Wohin soll exportiert werden?`
   - vollständiger Zielordner

## Start direkt aus einem Codex-Chat

Prompt an Codex:

```text
Exportiere diese lokale Session mit LOCAL_SESSION_EXPORTER nach <ZIELORDNER>.
```

Codex kann den nichtinteraktiven Aufruf verwenden:

```powershell
pwsh -NoProfile -File .\LOCAL_SESSION_EXPORTER.ps1 -Source AKTUELL -Destination '<ZIELORDNER>' -Title '<CHAT-TITEL>'
```

PowerShell 7 (`pwsh`) ist der verbindliche Interpreter.

`AKTUELL` wird über `CODEX_SESSION_ID` beziehungsweise `CODEX_THREAD_ID` aufgelöst. Ohne `-Title` wird ein kurzer Titel aus der ersten HUMAN-Nachricht abgeleitet.

Mehrere lokale Rollout-Dateien derselben Session-ID werden anhand ihres frühesten
`session_meta`-Zeitpunkts sortiert, unter erneuter Session-ID-Prüfung eingelesen und
zeilenweise dedupliziert. Ein Fragment mit einer anderen Session-ID bricht den Export ab.

Ist `-Title` bereits ein bestätigter Stamm im Format
`X_<THEMA>_GPT<YYMMDD>_EXP<YYMMDD>`, verwendet der Exporter ihn unverändert für den
Ordner sowie für `__CHAT.json`, `__CHAT.md` und `__SOURCE_CODEX.jsonl`.

## Datenschutz

- Standardmäßig werden nur Nachrichten der Rollen `user` und `assistant` in `CHAT.json` und `CHAT.md` übernommen.
- Die unveränderte `SOURCE_CODEX.jsonl` kann zusätzlich Systemanweisungen, Tool-Aufrufe, Pfade und sensible Inhalte enthalten.
- `auth.json`, Tokens und andere Dateien aus `.codex` werden niemals exportiert.
- Mit `-IncludeInternal` können interne Rollen ausdrücklich in die normalisierte Fassung aufgenommen werden; dies ist nicht der Standard.

## Portabilität

Der Ordner kann vollständig nach `MyFiles` verschoben werden. Er benötigt Windows PowerShell beziehungsweise PowerShell 7, aber keine externen Module.
