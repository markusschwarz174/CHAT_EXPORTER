# STARTPROMPT: selbsttragender Claude-Chat-Export

Exportiere diesen Claude-Chat als überprüfbares, selbsttragendes Archiv. Es gelten `ANLEITUNG_CHAT_EXPORT_260819.md` und `ANLEITUNG_CHAT_EXPORT_CODEX_261003.md` im selben Ordner. Dieser Prompt regelt nur, was für Claude anders ist.

Lies zuerst `CLAUDE.md`, [EXPORT_GATE.md](EXPORT_GATE.md) und [EXPORT_WORKFLOW.md](EXPORT_WORKFLOW.md).

## Werkzeug

```powershell
pwsh -NoProfile -File CHAT_EXPORTER\CHAT_EXPORTER.ps1 -Mode ClaudeArchive -SessionId <id> [-DryRun]
```

Das Einstiegsscript ruft `ENGINE/BUILDERS/BUILD_CLAUDE_CHAT_EXPORT.ps1` auf und erledigt Cleanup und Layoutprüfung. Den Builder nicht direkt aufrufen. Praxisnotizen und bekannte Probleme stehen in `CHAT_EXPORTER/EXPORTER_ANTHROPIC/`.

Der Builder liest die lokale Sitzungsdatei unter `%USERPROFILE%\.claude\projects\<projekt>\<session-id>.jsonl`. Ohne `-SessionId` nimmt er die zuletzt geschriebene Sitzung. Im laufenden Chat ist das dieser Chat. Ohne `-CutoffLine` endet der Export mit der letzten HUMAN-Nachricht, also mit dieser Exportanweisung.

Zielbasis ist ohne `-TargetBase` der Ordner `ENGINE/OUTPUT/EXPORTS`. Nennt HUMAN einen anderen Zielordner, gilt dieser.

## Ablauf

1. Die eigene Session-ID bestimmen und den Exporter mit `-SessionId <id> -DryRun` aufrufen. Erwartet: `gate = PRECHECK`, `result = READY`. Die Session-ID immer explizit übergeben, weil parallel laufende Chats sonst die neueste Sitzung sein können.
2. Die Vorschau prüfen:
   - Stimmen Titel, Startdatum und Cutoff-Nachricht?
   - Fehlen OUTPUTS, die im Chat per Shell entstanden sind, also mit `Copy-Item`, Skripten oder `git`? Diese mit `-OutputPaths` ergänzen.
   - Gibt es Dateien, die HUMAN bewusst ausgelassen hat? Diese mit `-IgnorePaths` angeben.
   - Fehlende Dateien, die mit `MISSING:` markiert sind, HUMAN konkret nennen. Nicht still rekonstruieren.
3. Den Exporter ohne `-DryRun` mit denselben Parametern und dem bestätigten `-CutoffLine`-Wert ausführen. Er schreibt das Archiv, kopiert den Verifier hinein und führt ihn aus. Erwartet: `gate = FINAL`, `result = PASS`.
4. Bei `FAIL` die Ursache aus `VERIFY_REPORT.json` beheben, zum Dry-Run in
   Schritt 1 zurueckkehren und den Export neu ausfuehren. Nichts als
   abgeschlossen melden und keinen `X_`-Namen vorschlagen.

Das Script exportiert:

- HUMAN-Nachrichten, auch nachgeschobene (`queued_command`), sowie Unterbrechungsmarker;
- Claude-Textblöcke als `commentary` oder `final_answer`;
- INPUTS: per `@` angehängte Dateien und eingefügte Bilder;
- OUTPUTS: Dateien aus Write, Edit, MultiEdit und NotebookEdit vor dem Cutoff;
- REFERENCE_ONLY: gelesene Dateien, Webabrufe, Websuchen, Scratchpad-Dateien.

Ausgeschlossen sind Systemprompt, system-reminder-Anhänge, Thinking, Tool-Aufrufe und Tool-Ausgaben, Task-Meldungen, Kontext-Zusammenfassungen und Subagenten.

OUTPUTS kopiert das Script im Stand zum Exportzeitpunkt. Wurde eine Datei nach dem Cutoff geändert, steht im Manifest `MODIFIED_AFTER_CUTOFF`. Das ist HUMAN zu melden.

## Namenskonvention

```text
<TITEL>_CLAUDE<STARTDATUM>_EXP<EXPORTDATUM>_<HHMM>
```

**Zuerst den Chatinhalt analysieren und einen aussagekräftigen Titel bestimmen; danach diesen Titel nach dem Exportschema normalisieren.**

Den nach [Titelregeln](EXPORT_TITLES.md) gewählten Titel bereits im Dry Run mit `-Title` übergeben. Startdatum ist der erste sichtbare Eintrag, Zeitzone `Europe/Zurich`.

## Abschlussmeldung

Kompakt melden:

- Zielordner;
- Zahl der Nachrichten, aufgeteilt nach HUMAN, nachgeschoben, Unterbrechung, commentary und final_answer;
- Zahl und Grösse der gesicherten INPUTS und OUTPUTS;
- fehlende, ignorierte oder nach dem Cutoff geänderte Dateien;
- Ergebnis der Verifikation;
- nur bei `gate = FINAL` und `result = PASS` den Wert `proposed_sidebar_name` unverändert als kopierbaren Namen `X_<TITEL>_CLAUDE<STARTDATUM>_EXP<EXPORTDATUM>_<HHMM>` für die Chatübersicht.

Die [kurze Abschlussmeldung und Chat-Aktionen](EXPORT_WORKFLOW.md) gelten auch hier. Automatisches Umbenennen ist nur mit einem offiziellen Werkzeug für genau diese Claude-Sitzung möglich. Verschieben erfolgt nur nach **OK EXPORTED**.

Keine Dateien löschen. Fehlende Artefakte nicht erfinden.

## Kurzaufruf

In einem abzuschliessenden Claude-Chat genügt:

> Exportiere diesen Chat mit ChatExporter.
