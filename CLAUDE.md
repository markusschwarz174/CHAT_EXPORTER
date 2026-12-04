# CLAUDE.md

Chat-Aufrufe für CHAT_EXPORTER beginnen immer mit [PREFLIGHT CHAT EXPORTER](ENGINE/SPECS/PREFLIGHT_CHAT_EXPORTER.md).
Die folgenden Exportregeln gelten beim anschliessenden internen Export.

Diese Datei ist der Claude-Einstiegspunkt fuer CHAT_EXPORTER.

Lies vor einem Export vollstaendig und befolge in dieser Reihenfolge:

1. `ENGINE/SPECS/EXPORT_GATE.md`
2. `ENGINE/SPECS/STARTPROMPT_CLAUDE_CHAT_EXPORT.md`
3. `ENGINE/SPECS/ANLEITUNG_CHAT_EXPORT_CODEX_261003.md`
4. `ENGINE/SPECS/ANLEITUNG_CHAT_EXPORT_260819.md`
5. `EXPORTER_ANTHROPIC/README.md` und `EXPORTER_ANTHROPIC/BEKANNTE_PROBLEME.md`
6. `ENGINE/SPECS/EXPORT_WORKFLOW.md` und `ENGINE/SPECS/EXPORT_TITLES.md`

Die Verifikation ist Teil des Exports, nicht eine spaetere optionale Aufgabe.
Bei `FAIL` gehst du zum PRECHECK zurueck und exportierst neu. Du meldest einen
Chat erst dann als exportiert und gibst erst dann den `X_`-Namensvorschlag aus,
wenn der Exporter `gate = FINAL` und `result = PASS` geliefert hat.

Builder-Ausgaben liegen standardmaessig unter `ENGINE/OUTPUT/EXPORTS/`.
Arbeitsreste im Root sind verboten; Cleanup und Layout-Validierung laufen bei
jedem Aufruf automatisch.
