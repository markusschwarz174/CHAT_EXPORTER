# Bekannte Probleme beim Claude-Export

## 2026-10-26: Abbruch unter StrictMode (gelöst in 2.1.2)

`CHAT_EXPORTER.ps1 -Mode ClaudeArchive` brach mit "Die Eigenschaft
`isSidechain` kann in diesem Objekt nicht gefunden werden" ab.

Ursache: Das Einstiegsscript setzt `Set-StrictMode -Version Latest`. Ein mit `&`
aufgerufenes Script erbt diesen Modus. Der Claude-Builder liest die JSONL
tolerant (`$record.isSidechain`, `$record.isMeta`, `$record.origin.kind`,
`$att.timestamp` und weitere). Neuere Claude-Code-Sitzungen lassen diese Felder
weg, und StrictMode wirft bei jedem fehlenden Feld.

Workaround bis dahin: Builder direkt aufrufen, danach Cleanup und
Layoutprüfung von Hand.

Fix: `BUILD_CLAUDE_CHAT_EXPORT.ps1` setzt `Set-StrictMode -Off` für den eigenen
Scope. Das Einstiegsscript und alle anderen Werkzeuge bleiben strikt.
Regressionstest: `ENGINE/TESTS/TEST_CLAUDE_EXPORT.ps1`.

## 2026-10-26: Kein `gate = FINAL` in der Ausgabe (gelöst in 2.1.2)

Der Claude-Builder gab nur `verification` aus, kein `gate` und kein `result`.
`CLAUDE.md` verlangt aber `gate = FINAL` und `result = PASS`. Bei FAIL warf der
Verifier zudem eine rohe Exception ohne Neustart-Hinweis.

Fix: Der Builder gibt jetzt wie der Codex-Weg aus:

- Dry-Run: `gate = PRECHECK`, `result = READY`,
  `proposed_sidebar_name_after_pass`;
- Export: `gate = FINAL`, `result = PASS`, `proposed_sidebar_name`,
  `verification_report`;
- Fehler: Abbruch mit `EXPORT_GATE_FAIL: ...` und Hinweis auf Neustart ab
  PRECHECK.

## Offen

- Dateien, die nur per Shell entstanden sind (`Copy-Item`, Skripte, `git`),
  erkennt der Builder nicht. Sie müssen mit `-OutputPaths` angegeben werden.
- Ändert Claude nach dem Cutoff noch Dateien (z. B. während des Exports),
  steht im Manifest `MODIFIED_AFTER_CUTOFF`. Das ist HUMAN zu melden.
