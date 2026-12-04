# STARTPROMPT — selbsttragender Codex-Chat-Export

Dieser interne Ablauf wird erst nach [PREFLIGHT CHAT EXPORTER](PREFLIGHT_CHAT_EXPORTER.md) und der HUMAN-Freigabe ausgeführt. Direkte Aufrufe zuerst zum PREFLIGHT leiten.

Lies zuerst `AGENTS.md`, [EXPORT_GATE.md](EXPORT_GATE.md) und [EXPORT_WORKFLOW.md](EXPORT_WORKFLOW.md).
Verwende fuer direkt gestartete Benutzerchats den Modus `CodexArchive` des
gemeinsamen Einstiegspunkts. `CodexRaw` ist nur ein kompatibler Alias und darf
das Gate nicht umgehen. Ist `thread_source=agent_created_thread` technisch
belegt, verwende den Opt-in-Modus `CodexOrchestratedArchive` und lies zusaetzlich
`EXPORTER_OPENAI/ORCHESTRATED_CHAT/README.md`.

## Verbindlicher Aufruf

1. PRECHECK:

```powershell
.\CHAT_EXPORTER.ps1 -Mode Preflight -ExportMode <CodexArchive|CodexOrchestratedArchive> -Approval '<HUMAN-Freigabezeile>' -Source AKTUELL -Title '<INHALTLICHER TITEL>' -DryRun
```

2. Titel, Nachrichtenzahl und deklarierte Inputs/Outputs pruefen.
3. Finaler Lauf mit demselben `-Title` und den PRECHECK-Werten für
   `-CutoffTimestampUtc` und `-CutoffSourceId`. Ergänze bei Bedarf
   `-CodexInputPaths` und `-CodexOutputPaths`. Verwende dieselbe Freigabezeile und denselben Exportmodus.
4. Die Verifikation erfolgt automatisch im selben Lauf.
5. Bei `FAIL`: Bericht lesen, Ursache beheben und zu Schritt 1 zurueckkehren.
   Nicht manuell fertigmelden.

## Auftrag

1. Bestimme die lokale Sitzungsquelle des aktuellen Chats und exportiere alle
   fuer HUMAN sichtbaren Nachrichten bis einschliesslich der HUMAN-Freigabe.
   In orchestrierten Arbeitschats bleibt der zugestellte Auftrag als Rolle
   `orchestrator` mit Quell-Thread-ID erhalten und wird nicht als HUMAN umgedeutet.
2. Erhalte den Nachrichtentext 1:1. Unterscheide bei ASSISTANT sichtbar zwischen `commentary` und `final_answer`.
3. Schließe System-/Developer-Anweisungen, internes Reasoning, Kontextprotokolle, Tool-Aufrufe und Tool-Ausgaben aus.
4. Erzeuge im vereinbarten Zielordner einen aussagekräftigen Chatordner und darin:

```text
CHAT_EXPORT.md
CHAT_EXPORT.json
ASSETS/
├── INPUTS/
├── OUTPUTS/
└── ASSET_MANIFEST.json
VERIFY_CHAT_ARCHIVE.ps1
VERIFY_REPORT.json
```

5. Sichere als `INPUTS` alle von HUMAN eingefügten, hochgeladenen oder als Chat-Anhang übergebenen Dateien byte-identisch. Ein sichtbarer Pfad im Nachrichtentext ist kein Ersatz für die Datei.
6. Sichere als `OUTPUTS` alle im Chat erzeugten oder materiell veränderten Dateien. Bei Repository-Arbeit ist ein exakter Snapshot des bestätigten Abschluss-Commits zulässig und gegenüber einer unvollständigen Einzelauswahl zu bevorzugen. Nicht zum Chat gehörende spätere Arbeitsbaumänderungen dürfen nicht in den Snapshot gelangen.
7. Dateien, die nur gelesen oder als externe Referenz konsultiert wurden, werden im Manifest als `REFERENCE_ONLY` aufgeführt und nicht automatisch kopiert.
8. Dokumentiere Umbenennungen und Verschiebungen als `path_history`, damit alte Chatlinks auf den archivierten Endstand aufgelöst werden können.
9. Erfasse für jede kopierte Datei mindestens:

- Rolle (`INPUT` oder `OUTPUT`)
- ursprünglicher Pfad
- Archivpfad
- Dateigröße
- SHA-256
- zugehörige Nachricht(en)
- Status (`COPIED`, `MISSING`, `REFERENCE_ONLY` oder `SUPERSEDED`)
- bei Repository-Dateien Commit und Repository-Pfad

10. Verwende JSON als maschinenlesbare Ground Truth und Markdown als lesbare Darstellung. Ergänze Exportzeit, Zeitzone, Thread-ID, Titel, Sitzungsquelle, Cutoff, Nachrichtenstatistik, Nachrichtenhashes und einen Fingerprint des gesamten Transkripts.
11. Verändere den 1:1-Nachrichtenteil beim Ergänzen des Assets-Nachweises nicht.
12. Der Exporter kopiert `VERIFY_CHAT_ARCHIVE.ps1` in den Chatordner und führt es automatisch aus. Liefere nur dann `PASS`, wenn:

- Markdown und JSON vorhanden und lesbar sind;
- alle Nachrichtenhashes und der Transkript-Fingerprint stimmen;
- jedes als `COPIED` deklarierte Asset existiert sowie Größe und SHA-256 stimmen;
- kein notwendiger Input oder Output den Status `MISSING` trägt.

## Ordner- und Dateinamens-Konvention für Chat-Exporte

### Verbindliche Normalisierung des Chatnamens

**Zuerst den Chatinhalt analysieren und einen aussagekräftigen Titel bestimmen; danach diesen Titel nach dem Exportschema normalisieren.**

Jeder exportierte Chat erhaelt einen vollstaendig eindeutigen normalisierten Namen nach diesem Schema:

```text
<TITEL>_<LLM><STARTDATUM>_EXP<EXPORTDATUM>_<HHMM>
```

- **TITEL:** aus der Analyse des Chatinhalts bestimmter aussagekraeftiger Titel, normalisiert in Grossbuchstaben und mit Unterstrichen
- **LLM:** `GPT` oder `CLAUDE`
- **STARTDATUM:** Datum des ersten Chat-Eintrags im Format `YYMMDD` (bei JSON aus `created_at` bestimmen)
- **EXPORTDATUM:** Datum des Exports im Format `YYMMDD`
- **HHMM:** lokale Exportzeit in der Zeitzone `Europe/Zurich`; vierstellig und ohne Doppelpunkt

## Abschlussmeldung

Verwende die [kurze Abschlussmeldung](EXPORT_WORKFLOW.md#kurze-abschlussmeldung).
Nach FINAL/PASS folgt die automatische Umbenennung für die bestätigte Chat-ID,
sofern die App sie unterstützt. Ein Verschieben nach EXPORTED erfordert das
anschliessende **OK EXPORTED**. Melde bei Repository-Snapshots auch den Commit.

Keine Dateien löschen. Fehlende Artefakte nicht erfinden oder still rekonstruieren.
