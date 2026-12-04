# AGENTS.md

Chat-Aufrufe für CHAT_EXPORTER beginnen immer mit [PREFLIGHT CHAT EXPORTER](ENGINE/SPECS/PREFLIGHT_CHAT_EXPORTER.md).
Die folgenden Exportregeln gelten beim anschliessenden internen Export.

Vor jeder Arbeit in diesem Ordner vollstaendig lesen:

1. `ENGINE/SPECS/EXPORT_GATE.md`
2. fuer Codex: `ENGINE/SPECS/STARTPROMPT_CODEX_CHAT_EXPORT.md`
3. fuer Claude: `ENGINE/SPECS/STARTPROMPT_CLAUDE_CHAT_EXPORT.md`
4. `ENGINE/SPECS/EXPORT_WORKFLOW.md` und `ENGINE/SPECS/EXPORT_TITLES.md`
5. fuer orchestrierte Codex-Arbeitschats zusaetzlich
   `EXPORTER_OPENAI/ORCHESTRATED_CHAT/README.md`

Ein Chat-Export ist nur bei automatisch erzeugtem `VERIFY_REPORT.json` mit
`result: PASS` abgeschlossen. Bei `FAIL` muss der Ablauf gemaess
`ENGINE/SPECS/EXPORT_GATE.md` ab PRECHECK neu gestartet werden. Ohne PASS darf kein
`X_`-Name vorgeschlagen werden.

Builder duerfen Ergebnisse nur unter `ENGINE/OUTPUT/` oder einem explizit
angegebenen externen Ziel ablegen. Temporaere Arbeitsdateien gehoeren in das
System-Temp und muessen in `finally` entfernt werden. Root-Abweichungen werden
automatisch nach `90_Papierkorb/` verschoben oder durch das Layout-Gate blockiert.
