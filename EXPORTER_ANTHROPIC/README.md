# EXPORTER_ANTHROPIC

Unterlagen für Exporte von Claude-Code-Sitzungen (Claude-App, Code-Tab, CLI).
Für ChatGPT ist `EXPORTER_OPENAI_CLOUD/` zuständig, für Codex
`ENGINE/SPECS/STARTPROMPT_CODEX_CHAT_EXPORT.md`.

| Datei | Inhalt |
|---|---|
| `README.md` | diese Übersicht, Kurzaufruf, Ablauf |
| `UNTERSCHIEDE_GPT_CLAUDE.md` | was beim Claude-Weg anders ist als bei GPT/Codex |
| `BEKANNTE_PROBLEME.md` | gelöste und offene Probleme mit Datum |

Die verbindlichen Regeln stehen weiter in `ENGINE/SPECS/EXPORT_GATE.md` und
`ENGINE/SPECS/STARTPROMPT_CLAUDE_CHAT_EXPORT.md`. Dieser Ordner wiederholt sie nicht,
er sammelt die Praxis dazu.

## Kurzaufruf im abzuschliessenden Claude-Chat

> Lies und befolge `CHAT_EXPORTER/ENGINE/SPECS/STARTPROMPT_CLAUDE_CHAT_EXPORT.md`. Zielbasis: `<ZIELORDNER>`.

Ohne Zielbasis landet das Archiv unter `ENGINE/OUTPUT/EXPORTS/`. Für einen
dauerhaften Export `-TargetBase` auf `95_CHATS_EXPORTED` setzen.

## Ablauf

Immer über das Einstiegsscript, nicht über den Builder direkt. Nur so laufen
Cleanup und Layoutprüfung automatisch mit.

1. Session-ID bestimmen. Sie ist der Dateiname unter
   `%USERPROFILE%\.claude\projects\<projekt>\<session-id>.jsonl`. Im laufenden
   Chat ist es meist die zuletzt geschriebene Datei, bei parallelen Chats aber
   nicht zwingend. Darum die ID immer explizit übergeben.

2. PRECHECK:

   ```powershell
   pwsh -NoProfile -File .\CHAT_EXPORTER.ps1 -Mode ClaudeArchive `
     -SessionId <ID> -DryRun
   ```

   Erwartet: `gate = PRECHECK`, `result = READY`. Prüfen: Titel, Startdatum,
   `cutoff_message_preview`, Nachrichtenzahl, `MISSING:`-Einträge bei
   `outputs`.

3. Fehlende Shell-Outputs mit `-OutputPaths`, bewusst ausgelassene Dateien mit
   `-IgnorePaths`, abweichenden Titel mit `-Title` ergänzen.

4. Export mit denselben Parametern ohne `-DryRun`. Erwartet:
   `gate = FINAL`, `result = PASS`, dazu `proposed_sidebar_name`.

5. Nur bei `FINAL` + `PASS` den Wert `proposed_sidebar_name` unverändert an
   HUMAN geben. Bei `EXPORT_GATE_FAIL` bricht der Builder ab, das Archiv bleibt
   zur Diagnose liegen. `VERIFY_REPORT.json` lesen, Ursache beheben, ab Schritt 2
   neu.

## Regressionstest

```powershell
pwsh -NoProfile -File .\CHAT_EXPORTER.ps1 -Mode Test
```

`ENGINE/TESTS/TEST_CLAUDE_EXPORT.ps1` baut eine synthetische Claude-Sitzung mit
gemischten Feldern (mit und ohne `isSidechain`/`isMeta`) und exportiert sie über
`CHAT_EXPORTER.ps1` mit StrictMode. Der Test erwartet PRECHECK/READY und
FINAL/PASS.
