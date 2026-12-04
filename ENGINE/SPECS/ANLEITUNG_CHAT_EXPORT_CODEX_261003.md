# ERGÄNZUNG — selbsttragende Codex-Chatarchive

Diese Ergänzung gilt zusammen mit `ANLEITUNG_CHAT_EXPORT_260819.md`. Die ältere Anleitung regelt Ground Truth, Benennung, Dubletten, Rekonstruktion und Abschlusskontrolle bereits sinnvoll. Für lokale Codex-Chats kommen folgende verbindliche Punkte hinzu.

## 1. Drei getrennte Ebenen

Ein vollständiges Chatarchiv besteht aus:

1. `CHAT_EXPORT.json` als Ground Truth der sichtbaren Nachrichten und Metadaten;
2. `CHAT_EXPORT.md` als lesbare 1:1-Darstellung;
3. `ASSETS` mit tatsächlich kopierten Inputs und Outputs.

Ein Pfad oder Markdown-Link im Transkript ist nur eine Referenz. Er sichert die referenzierte Datei nicht.

## 2. Asset-Klassen

| Klasse | Behandlung |
|---|---|
| `INPUT` | Von HUMAN eingefügte oder hochgeladene Datei byte-identisch nach `ASSETS/INPUTS` kopieren. |
| `OUTPUT` | Im Chat erzeugte oder materiell veränderte Datei nach `ASSETS/OUTPUTS` kopieren. |
| `REFERENCE_ONLY` | Nur konsultierte externe Quelle nicht kopieren, aber im Manifest aufführen. |
| `SUPERSEDED` | Früherer Pfad oder Name im Manifest auf den archivierten Nachfolger abbilden. |
| `MISSING` | Konkret nennen; nie durch still erfundenen Inhalt ersetzen. |

## 3. Repository-Arbeit

Bei einem Chat mit vielen zusammengehörenden Repository-Änderungen ist ein Snapshot des bestätigten Abschluss-Commits die stabilste Output-Sicherung. Der Snapshot:

- stammt exakt aus dem Commit, nicht aus einem später veränderten Arbeitsbaum;
- enthält keine `.git`-Daten;
- wird entpackt im Archiv aufbewahrt;
- besitzt pro Datei Größe und SHA-256 im Manifest;
- dokumentiert Commit, Branch und ursprünglichen Repository-Pfad.

Frühere Namen werden über `path_history` auf den endgültigen Pfad aufgelöst.

## 4. Ordner- und Dateinamens-Konvention für Chat-Exporte

### Verbindliche Normalisierung des Chatnamens

**Zuerst den Chatinhalt analysieren und einen aussagekräftigen Titel bestimmen; danach diesen Titel nach dem Exportschema normalisieren.**

Jeder exportierte Chat erhaelt einen vollstaendig eindeutigen normalisierten Namen nach diesem Schema:

```text
<TITEL>_<LLM><STARTDATUM>_EXP<EXPORTDATUM>_<HHMM>
```

In der Seitenleiste des Ursprungsdienstes wird dem normalisierten Namen zusätzlich das sichtbare Präfix `X_` vorangestellt:

```text
X_<TITEL>_<LLM><STARTDATUM>_EXP<EXPORTDATUM>_<HHMM>
```

`X_` bedeutet: Der Chat ist vollständig exportiert und archivierungsseitig bestätigt. Es gehört **nicht** zum Archivordner und nicht zu den Archivdateien. Ein Chat darf erst nach erfolgreicher Ablage und Kontrolle mit `X_` markiert werden.

- **TITEL:** aus der Analyse des Chatinhalts bestimmter aussagekraeftiger Titel, normalisiert in Grossbuchstaben und mit Unterstrichen
- **LLM:** `GPT` oder `CLAUDE`
- **STARTDATUM:** Datum des ersten Chat-Eintrags im Format `YYMMDD` (bei JSON aus `created_at` bestimmen)
- **EXPORTDATUM:** Datum des Exports im Format `YYMMDD`
- **HHMM:** lokale Exportzeit in der Zeitzone `Europe/Zurich`; vierstellig und ohne Doppelpunkt

## 5. Minimalstruktur

```text
<CHATORDNER>/
├── CHAT_EXPORT.md
├── CHAT_EXPORT.json
├── ASSETS/
│   ├── INPUTS/
│   ├── OUTPUTS/
│   └── ASSET_MANIFEST.json
├── VERIFY_CHAT_ARCHIVE.ps1
└── VERIFY_REPORT.json
```

## 6. Wiederholbarer Start

In einem abzuschliessenden Codex-Chat genügt künftig:

> PREFLIGHT CHAT EXPORTER

Die Routine übergibt nach `OK – Zielordner: <Pfad>` an den internen Codex-Export.

Der Startprompt und `VERIFY_CHAT_ARCHIVE.ps1` müssen an einem stabilen Ort liegen. Der Verifier prüft Nachrichtentexte, Transkript-Fingerprint sowie Größe und SHA-256 aller kopierten Assets.

Nach einem erfolgreichen `PASS` erzeugt der Exporter außerdem einen unmittelbar kopierbaren Namen für die linke Chatübersicht:

```text
X_<TITEL>_<LLM><STARTDATUM>_EXP<EXPORTDATUM>_<HHMM>
```

`X_` ist ein sichtbarer Abschlussmarker. Es gehört weder zum Archivordner noch zu den Dateien. Solange Assets fehlen oder die Prüfung `FAIL` meldet, darf dieser Marker nicht vergeben werden.

## 7. Abschlusskriterium

Ein Codex-Chat ist erst vollständig exportiert, wenn `VERIFY_REPORT.json` den Status `PASS` trägt und kein erforderlicher Input oder Output als `MISSING` geführt wird. Ein reiner Markdown-/JSON-Export ohne `ASSETS` ist ein Nachrichtenexport, aber kein selbsttragendes Chatarchiv.
