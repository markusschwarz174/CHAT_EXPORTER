# Unterschiede GPT/Codex und Claude

| Punkt | GPT/Codex | Claude |
|---|---|---|
| Quelle | Codex-JSONL oder `conversations.json` | `%USERPROFILE%\.claude\projects\<projekt>\<session-id>.jsonl` |
| Modus | `CodexArchive` | `ClaudeArchive` |
| Builder | `ENGINE/BUILDERS/BUILD_CODEX_CHAT_EXPORT.ps1` | `ENGINE/BUILDERS/BUILD_CLAUDE_CHAT_EXPORT.ps1` |
| Namenskürzel | `_GPT<START>_EXP<EXPORT>_<HHMM>` | `_CLAUDE<START>_EXP<EXPORT>_<HHMM>` |
| Titel | `-Title` beim finalen Export Pflicht | aus dem Chattitel der Claude-App (`custom-title`), sonst erste HUMAN-Nachricht |
| Rohquelle im Archiv | `SOURCE_CODEX.jsonl` liegt bei | nicht kopiert, nur als REFERENCE_ONLY geführt (enthält Systemprompt und Tool-Daten) |
| Cutoff | Ende der Session | letzte HUMAN-Nachricht, also die Exportanweisung; sonst `-CutoffLine` |
| Phasen | user, commentary, final_answer | dazu `interrupt_marker` und `source = queued_command` |
| Outputs | `-CodexOutputPaths` | automatisch aus Write/Edit/MultiEdit/NotebookEdit, Shell-Dateien mit `-OutputPaths` |
| Gate-Ausgabe | `gate`, `result`, `proposed_sidebar_name` | gleich (seit 2.1.2, vorher fehlte `gate`) |

## Eigenheiten der Claude-JSONL

- Die Felder ändern sich mit der Claude-Code-Version. Neuere Einträge haben
  oft kein `isSidechain`, kein `isMeta`, kein `origin`. Der Builder muss
  fehlende Felder als "nicht gesetzt" lesen.
- HUMAN-Nachrichten erkennt der Builder an `origin.kind = human`. Fehlt
  `origin` bei einem `user`-Eintrag, zählt er nicht als HUMAN. Falls ein
  PRECHECK zu wenige HUMAN-Nachrichten zeigt, zuerst das prüfen.
- Nachgeschobene Nachrichten (während Claude arbeitet) stehen als
  `attachment` vom Typ `queued_command`, nicht als `user`.
- Subagenten (`isSidechain = true`) und Kontext-Zusammenfassungen
  (`isCompactSummary`) fallen raus. Die Zahl der Komprimierungen steht in
  `statistics.context_compactions`.
