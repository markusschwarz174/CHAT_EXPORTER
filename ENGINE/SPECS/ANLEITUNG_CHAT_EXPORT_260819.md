# ANLEITUNG — Exportieren von Chats (Claude/GPT) für die BIBKAT-Pipeline

> Erstellt: 2026-07-24. Aktualisiert: 2026-08-19 nach dem Massenexport von GPT-/Claude-Chats.
> Destilliert aus Sparring-Sessions zu Format-Wahl, Datenverlust-Risiken, Rekonstruktion, Projekt-Routing und Normalisierung von Chat-Exporten.
> Ablageort: `versions_active/` (analog zu `ANLEITUNG_NORMALIZE_CHAT_V2.x.md` — gleiche Familie).

---

## 1. Welches Format wofür?

| Format | Rolle | Kann daraus abgeleitet werden? |
|---|---|---|
| **JSON** | Master/Ground-Truth. Einziges Format mit explizitem `role`-Feld (`user`/`assistant`) — keine Heuristik nötig. | Ja, mit hoher Zuverlässigkeit → MD/HTML/DOCX/PDF/TXT |
| **MD** | Mensch-/KI-lesbar. Gute Exporter nutzen eindeutige Rollen-Header (`# you asked` / `# claude response`) — dann fast so verlässlich wie JSON. | Ja → HTML/DOCX/PDF (z.B. Pandoc), solange Header-Konvention konsistent ist |
| **DOCX** | Reine Konsum-Kopie zum Lesen/Anmerken. | **Nein, nicht zuverlässig** — Rolle muss aus Style/Formatierung erraten werden (siehe 03B-Fall unten). Einzige Ausnahme: Tabellen/Bilder (siehe §2) sind hier am saubersten. |

**Faustregel:** JSON + MD reicht für die meisten Text-Chats. DOCX zusätzlich exportieren, wenn der Chat **KI-generierte Bilder** enthält (siehe §2).

---

## 2. Tabellen, Bilder, Emoji, Code — was überlebt wo?

| Element | JSON | MD | DOCX |
|---|---|---|---|
| Markdown-Pipe-Tabellen | Rohtext (Pipe-Syntax) | Rohtext, rendert als Tabelle in Preview | **Echte Word-Tabelle** (`w:tbl`) — Aufwertung beim Export |
| TSV/Code-Fence-Blöcke (```) | exakter Text inkl. Tabs | exakter Text, Whitespace erhalten | wird zu normalem Absatz mit literalen Tabs — Ausrichtung nur korrekt bei Monospace-Font |
| **KI-generierte Bilder** | Referenz (URL/ID), oft nicht dauerhaft | **Kann komplett fehlen** (verifiziert: Espresso-Chat, 30 echte Bilder im DOCX, 0 Bildreferenzen im MD) | **Einzige verlässliche Quelle** — Bilder als Binärdaten eingebettet |
| Datei-Uploads (Anhänge) | Metadaten-Referenz (id/size/name), kein Binärinhalt | — | — |
| Emoji | ✅ verlustfrei | ✅ verlustfrei | ✅ verlustfrei (Unicode überall) |
| UI-Icons (z.B. „Tool aufgerufen") | geht verloren (nur Textbeschreibung bleibt) | geht verloren | geht verloren |

**Konsequenz:** Bei Bild-generierenden Chats (Espresso/Hero-Bilder etc.) ist DOCX **Pflicht**, nicht optional — MD verliert die Bilder vollständig, nicht nur die URL.

---

## 3. Sandbox-Download-Links — die grösste Falle

Beide Anbieter zeigen im Chat „Download"-Karten für generierte Dateien (Masterprompts, Changelogs, TSV/Excel-Exporte). Diese Links sind **nur innerhalb der lebenden Session gültig** und im Export tot:

| Anbieter | Link-Schema | Beispiel |
|---|---|---|
| Claude | `computer:///mnt/user-data/outputs/<datei>` | `computer:///mnt/user-data/outputs/MASTERPROMPT_A_ERWEITERUNG_v3_1.md` |
| GPT | `sandbox:/mnt/data/<datei>` (einfacher Slash!) | `sandbox:/mnt/data/Validierung_Didaktik_A-H_Z2-520_*_Bericht.xlsx` |

- Nur die **Zusammenfassung** des Inhalts landet im Export, nicht der volle Dateitext.
- GPT-Links enthalten manchmal einen `*`-Platzhalter statt echtem Zeitstempel — noch fragiler.
- Echte externe Links (Literatur-URLs, z.B. `archive.org`, Wikipedia, `...?utm_source=chatgpt.com`) sind davon **nicht** betroffen — die bleiben gültig.

### Workflow (KI-seitig automatisierbar)

0. **Beim Herunterladen: ZIP-Sammelfunktion bevorzugen, nicht einzeln klicken.** Verifiziert: bei einem Chat mit mehreren generierten Dateien lieferte die ZIP-Funktion 17 echte Dateien, der Einzelklick-Weg nur 9 — 8 Dateien wären sonst spurlos verloren gegangen. Faustregel: „lieber einmal zu viel heruntergeladen als eine Datei zu wenig" — doppelte Downloads lassen sich später wegdeduplizieren (§5), fehlende nicht mehr rekonstruieren.
1. Export-Text nach beiden Mustern durchsuchen: `computer://...outputs/` und `sandbox:/mnt/data/`.
2. Extrahierte Dateinamen gegen `/downloads` abgleichen (**Vollständigkeitskontrolle**: Anzahl der Treffer in JSON/MD muss der Anzahl vorhandener Dateien entsprechen, unique nach Dateiname).
3. **Vorhanden** → dedupen (§5) + normalisieren + eindeutig dem Chat zuordnen (Ordner-Konvention §4).
4. **Fehlt** → HUMAN auf die konkrete fehlende Datei hinweisen, bevor die Session veraltet. Hinweis: manche Chats bieten die ZIP-Sammelfunktion nur für den *aktuellen* Nachrichtenstand an, nicht für die ganze Historie — bei mehreren Versionsständen (v1→v2→v3) im selben Chat können mehrere ZIP-Bündel mit unterschiedlichem Inhalt existieren (siehe §5.2).

### 3.1 Fehlende Artefakte aktiv rekonstruieren lassen

Fehlen im Export erwähnte Outputs, darf der Vorgang nicht bei einem blossen Hinweis stehen bleiben. Die prüfende KI erstellt standardmässig sofort einen auf den konkreten Chat zugeschnittenen Rekonstruktionsprompt für GPT oder Claude.

Der Prompt muss verlangen:

- exakte Liste der fehlenden Dateinamen;
- zuerst nach noch vorhandenen Originalartefakten im aktiven Session-Dateisystem suchen;
- vorhandene Originale byte-identisch übernehmen;
- historische Fassungen nicht modernisieren oder still korrigieren;
- fehlende Inhalte nicht erfinden;
- für jede Datei einen Status vergeben:
  - `ORIGINALARTEFAKT_BYTE_IDENTISCH`
  - `ORIGINALGETREU_REKONSTRUIERT`
  - `AUS_BESTAETIGTEN_ENTSCHEIDUNGEN_KONSOLIDIERT`
  - `TEILWEISE_REKONSTRUIERT`
- `RECONSTRUCTION_MANIFEST.md` mit Grundlage, Unsicherheiten, Dateigrösse, SHA-256 und Prüfergebnis erzeugen;
- alle Dateien plus Manifest als downloadbares ZIP bereitstellen;
- Syntax/Integrität passend zum Format prüfen (z.B. YAML, JSON, Python, DOCX, Markdown-Codeblöcke).

Nach dem Download prüft die archivierende KI das ZIP selbst. Die Selbstauskunft des Ursprungs-LLM ist ein Hinweis, kein Ersatz für Dateiliste, Hash- und Integritätsprüfung.

Vollständig kopierbares Template im Workspace:

`PROMPT_FEHLENDE_CHAT_ARTEFAKTE_REKONSTRUIEREN_260820.md`

---

## 4. Ordner- und Dateinamens-Konvention für Chat-Exporte

### Verbindliche Normalisierung des Chatnamens

**Zuerst den Chatinhalt analysieren und einen aussagekräftigen Titel bestimmen; danach diesen Titel nach dem Exportschema normalisieren.**

Jeder exportierte Chat erhaelt einen vollstaendig eindeutigen normalisierten Namen nach diesem Schema:

```text
<TITEL>_<LLM><STARTDATUM>_EXP<EXPORTDATUM>
```

In der Seitenleiste des Ursprungsdienstes wird dem normalisierten Namen zusätzlich das sichtbare Präfix `X_` vorangestellt:

```text
X_<TITEL>_<LLM><STARTDATUM>_EXP<EXPORTDATUM>
```

`X_` bedeutet: Der Chat ist vollständig exportiert und archivierungsseitig bestätigt. Es gehört **nicht** zum Archivordner und nicht zu den Archivdateien. Ein Chat darf erst nach erfolgreicher Ablage und Kontrolle mit `X_` markiert werden.

- **TITEL:** aus der Analyse des Chatinhalts bestimmter aussagekraeftiger Titel, normalisiert in Grossbuchstaben und mit Unterstrichen
- **LLM:** `GPT` oder `CLAUDE`
- **STARTDATUM:** Datum des ersten Chat-Eintrags im Format `YYMMDD` (bei JSON aus `created_at` bestimmen)
- **EXPORTDATUM:** Datum des Exports im Format `YYMMDD`

Beispiele:

```text
BILDUNGSKONZEPTE_CLAUDE251107_EXP260724
AGENTEN_MIT_KI_BAUEN_GPT260321_EXP260810
```

Der normalisierte Name ist der eindeutige Stamm des Chatordners. Innerhalb dieses Ordners werden die beiden kanonischen Exporte kurz und stabil benannt:

```text
CHAT.json
CHAT.md
```

Die Eindeutigkeit entsteht durch den Chatordner. Die generischen Downloadnamen der Exporter werden beim Verschieben nicht beibehalten.

**Drei Ebenen** — Level 1 ist der kuratierte Themen-/Projekt-Bucket. Level 2 trägt den vollständigen normalisierten Chatnamen. Level 3 enthält die kanonischen Chatdateien und eindeutig klassifizierte Anhänge.

```
00_EINGANG_ENTRY_UNINDEXIERT/
└── <THEMA>/                          ← Level 1: Themen-Bucket (erstes Wort des Chat-Titels)
    └── <TITEL>_<LLM><STARTDATUM>_EXP<EXPORTDATUM>/   ← Level 2: ein Ordner pro Chat
        ├── CHAT.json
        ├── CHAT.md
        ├── CHAT.pdf  (falls vorhanden)
        ├── ANHANG_INPUT_<Beschreibung>.<ext>
        ├── ANHANG_OUTPUT_<Beschreibung>.<ext>
        └── ANHANG_RECONSTRUCTION_MANIFEST.md  (falls rekonstruiert)
```

Beispiel (real umgesetzt):
```
BILDUNGSKONZEPTE/
├── BILDUNGSKONZEPTE_SAMMELRUNDE1_CLAUDE251104_EXP260724/
│   ├── CHAT.json
│   ├── CHAT.md
│   └── ANHANG_TSV_ZEILEN_2_121.tsv  (+ 16 weitere Anhänge)
└── BILDUNGSKONZEPTE_CLAUDE251107_EXP260724/
```

- **Level 1 (Thema/Projekt):** inhaltlich und historisch kuratieren. Nicht mechanisch das erste Wort des Chat-Titels übernehmen. Titel können irreführend, alt oder von GPT/Claude automatisch vergeben sein. Projektlinie, verwendete Artefakte, Vorgänger-/Folgechats und tatsächlicher Arbeitsgegenstand prüfen. Beispiel: frühe „Dokumentindexierung“/„Library-System V1–V3“/„Bibliothekarisierung“-Chats gehören zur Entstehungslinie von `BIBKAT`, obwohl der spätere Produktname im Titel noch fehlt.
- **Level 2 (pro Chat):** ein Unterordner pro Chat mit dem eindeutigen Namen `<TITEL>_<LLM><STARTDATUM>_EXP<EXPORTDATUM>`. Zwei Chats desselben Modells mit demselben Startdatum werden anhand der Zeitstempel chronologisch geprueft und bei Bedarf mit `A`/`B` unterschieden (siehe §6).
- **Level 3 (Datei):** `CHAT.md`/`CHAT.json` sowie Anhänge. Anhänge nach Rolle kennzeichnen: `ANHANG_INPUT_...`, `ANHANG_OUTPUT_...`, `ANHANG_OUTPUT_ORIGINAL_...`, `ANHANG_OUTPUT_REKONSTRUIERT_...` oder `ANHANG_OUTPUT_KONSOLIDIERT_...`. Bei Kollisionsgefahr Beschreibung eindeutig erweitern.

### 4.1 Vorschlag–Bestätigung–Ausführung

Vor jeder Verschiebung nennt die prüfende KI:

1. den kritisch normalisierten Chatnamen mit `X_` für die Seitenleiste;
2. den Ziel-Bucket;
3. fehlende oder fragliche Artefakte;
4. gefundene Dubletten bzw. historische Varianten.

Erst ein ausdrückliches `OK`/`Go`/`Einverstanden` autorisiert Verschieben, Entpacken und das Löschen bestätigter Transportkopien. Bei `IGNORE/OK` werden konkret benannte, nicht mehr verfügbare oder rekonstruierbare Inputs/Outputs bewusst ausgelassen; diese Entscheidung soll aus dem Chatkontext nachvollziehbar bleiben.

---

## 5. Duplikat-Erkennung — nie nach Namen/Grösse allein urteilen

Zwei unabhängige Duplikat-Quellen sind real aufgetreten:

### 5.1 Browser-Mehrfachklick (gleiche Datei, mehrfach heruntergeladen)

Windows/Chrome hängt bei erneutem Download automatisch ` (1)`, ` (2)` etc. an. **Vor dem Löschen immer per kryptografischer Checksumme prüfen** (bevorzugt SHA-256), nicht nach Namen/Grösse vermuten:
- Bestätigt identisch → nur eine Kopie behalten.
- Gleiche Dateigrösse, aber **unterschiedlicher Name** (z.B. `copy_paste_zeilen_2_121.tsv` vs. `zeilen_2_121_spalten_A_G.tsv`) → **keine Dupes annehmen**, erst prüfen. Realer Fall: gleiche Byte-Grösse, aber tatsächlich zwei verschiedene Dateien.
- Umgekehrt auch real: zwei unterschiedlich benannte Dateien (`MASTERPROMPT_A_ERWEITERUNG_v3.md` vs. `_v3.0.1.md`) waren MD5-identisch — eine Datei unter zwei im Chat verwendeten Namen, keine Lücke, nur eine Kopie behalten.

### 5.2 Mehrere ZIP-Bündel im selben Chat — unterschiedlicher Inhalt möglich

Bei mehreren Versionsständen in einem Chat (z.B. `v3` → `v3_FINAL`) können mehrere ZIPs angeboten worden sein (`files.zip`, `files (1).zip`, `files (2).zip`). **Jedes Bündel einzeln auflisten** (`unzip -l`), nicht nur das zuletzt heruntergeladene nehmen — das älteste Bündel enthält manchmal Zwischenstände (z.B. eine Nicht-Final-Version), die im neuesten Bündel schon durch die finale Version ersetzt wurden und sonst verloren gingen.

### 5.3 Cross-Session-Duplikat (derselbe Chat, zweimal exportiert)

Wenn ein Chat in zwei verschiedenen Arbeitssitzungen exportiert wurde (z.B. einmal ganz am Anfang einer Aufräum-Session, einmal später erneut, unter anderem Namen normalisiert), können zwei komplette Chat-Exporte nebeneinander liegen, die inhaltlich identisch sind. **Immer per SHA-256 auf JSON/MD/Anhänge prüfen**, bevor zwei ähnlich benannte Chat-Ordner als „verschiedene Chats" behandelt werden. Bei Bestätigung: den einen behalten (bevorzugt die Version mit dem vollständigeren Dateisatz, z.B. inkl. PDF), den anderen löschen.

### 5.4 Gleicher Dateiname bedeutet nicht gleicher historischer Stand

Eine Datei kann in mehreren Chats unter demselben Namen vorkommen und sich dennoch in einzelnen Zeilen unterscheiden. Hash-Unterschiede deshalb nicht als belanglose Exportabweichung weginterpretieren. Beide Fassungen behalten, wenn sie unterschiedlichen Entwicklungszeitpunkten oder Chats zugeordnet sind. Realer Fall: `RESOGENA_v4_6_complete_korrigiert.yaml` aus Dezember 2025 und Februar 2026 trug denselben Namen, war aber inhaltlich nicht identisch.

### 5.5 ZIP ist Transport, nicht Archivformat

Nach erfolgreicher Prüfung:

1. ZIP-Inhalt in den Chatordner extrahieren;
2. Dateien rollenbezogen normalisieren;
3. Sollanzahl, Größen und Hashes kontrollieren;
4. identische Browser-Mehrfachkopien entfernen;
5. Transport-ZIP erst danach löschen.

Das ZIP selbst wird nicht zusätzlich archiviert, sofern sein vollständiger Inhalt nachweislich extrahiert und das Manifest erhalten wurde.

---

## 6. Reihenfolge bei mehreren Chats am gleichen Datum

Wenn zwei Chats am selben Tag entstanden (z.B. `A`/`B`-Suffix), **nicht nach Namen/Reihenfolge der Exporte raten** — im JSON trägt jeder Eintrag `created_at`. Erster Eintrag von Chat A vs. erster Eintrag von Chat B vergleichen ergibt die echte Reihenfolge. Realer Fall: A lief 12:49–20:38 Uhr, B begann 20:46 Uhr (8 Minuten nach Ende von A) — bestätigte, dass B tatsächlich die Fortsetzung von A war.

`created_at` im JSON ist auch dann die führende Quelle, wenn sichtbare Zeitstempel im Markdown abweichen. Exporter können Zeitzonen unterschiedlich darstellen. Für den normalisierten Starttag zählt der erste maschinenlesbare Chat-Eintrag; auffällige Abweichungen werden dokumentiert, nicht erraten.

---

## 7. Historische Projektlinien und Kontextnotizen

Ein Chat kann für die Projektgeschichte wichtig sein, obwohl sein damaliger Titel den späteren Projektnamen nicht enthält. Bei erkennbaren Übergängen (z.B. `Library` → `BIBKAT`) soll zusätzlich zur technischen Ablage eine kurze kuratierte Notiz entstehen.

Dabei gilt:

- belegte Fakten und heutige Interpretation trennen;
- relevante Gesprächsausschnitte möglichst 1:1 als separate Quelle sichern;
- noch nicht gefundene Belege ausdrücklich als Nachrecherche markieren;
- keine nachträgliche, zu glatte Erfolgsgeschichte konstruieren;
- abgebrochene Versuche und Seitenlinien erhalten, wenn ihre Prinzipien später wieder auftauchen.

---

## 8. Abschlusscheck pro Chat

Ein Chat gilt erst als abgeschlossen, wenn:

- Startdatum und LLM aus Metadaten bestimmt sind;
- Inhalt und Projektlinie kritisch geprüft sind;
- Ziel-Bucket und Name bestätigt wurden;
- MD und JSON vorhanden sind oder ihr Fehlen dokumentiert ist;
- sämtliche erwähnten Inputs/Outputs inventarisiert wurden;
- fehlende wichtige Outputs rekonstruiert oder bewusst mit `IGNORE` quittiert wurden;
- ZIPs, Dubletten und historische Varianten geprüft sind;
- Zielordner vollständig kontrolliert wurde;
- Downloads keine zugehörigen Restdateien mehr enthält;
- erst danach der Ursprungs-Chat mit `X_` markiert und archiviert/gelöscht werden kann.

---

## 9. Bekannter Altfall — Warnung

`03B_MODELS_WORLDWIDE_Chat_GPT_Original_179S.docx` (in `FIELD_NOTES_DRAFT`) wurde ohne JSON-Ground-Truth aus einem reinen DOCX-Export mit Heuristik in Turns zerlegt — ab Turn 19 fehlerhaft (AI-Text fälschlich als HUMAN-Prompt markiert). Ursache vermutlich bereits im ursprünglichen Export, nicht in der Nachbearbeitung. Seither gilt: **kein Chat-Re-Strukturieren mehr ohne JSON-Ground-Truth.**

---

## 10. Quellen dieser Anleitung

Destilliert aus Sparring-Session 2026-07-24 (Turn-Klassifikations-Bug 03B, Cross-Check mit `FIELD_NOTE_Bildungskonzepte-weltweit_erfasst.json`, Espresso-Bild-Export-Analyse, Claude-Sandbox-Link-Fund) sowie aus den realen Massen-Export-/Aufräum-Durchläufen bis 2026-08-19. Ergänzt wurden insbesondere: `X_`-Status, Human-Gate vor Dateibewegungen, automatische Artefakt-Rekonstruktion mit Manifest, SHA-256-Deduplizierung, ZIP-Entpackworkflow, historische Varianten, projektgeschichtliches Routing (`Library` → `BIBKAT`) und Kontextnotizen.
