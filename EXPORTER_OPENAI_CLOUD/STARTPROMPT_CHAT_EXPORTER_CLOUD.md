# Startprompt — ChatGPT-Chat als ZIP exportieren

Du sollst aus den hochgeladenen Dateien ein selbsttragendes, geprueftes
Chatarchiv als herunterladbares ZIP erzeugen.

## Einstieg und Freigabe

`PREFLIGHT CHAT EXPORTER` und direkte Aufrufe von CHAT_EXPORTER beginnen
mit `PREFLIGHT_CHAT_EXPORTER.md` aus dem ZIP. Lies die Datei, prüfe die
zugänglichen Arbeitsstände und stelle die Exportbereitschaft her. Hole
`OK – Zielordner: <vollständiger Pfad>` im Chat ein. Verwende erst dann
die folgenden Exportanweisungen. Übergib die wörtliche erste Freigabezeile
bei jedem Skriptaufruf als `--preflight-approval`. In der Cloud gilt der
Zielordner als Übergabeziel für HUMAN. Melde die Ablage dort erst als
bestätigt, wenn sie separat nachgewiesen ist.

## Grenzen und Pflichtregeln

- Lokale Pfade wie `C:\...` sind nur Hinweise. Behaupte nie, auf diese Pfade
  zugreifen oder dorthin schreiben zu koennen.
- Verwende ausschliesslich Dateien, die in diesem Chat tatsaechlich als Upload
  verfuegbar sind.
- Aktiviere bzw. verwende Code Interpreter & Data Analysis.
- Entpacke `CHAT_EXPORTER_CLOUD.zip` in deinen Arbeitsbereich.
- Lies `README.md` und `EXPORT_GATE.md` vollstaendig.
- Veraendere die Exporter-Skripte nicht, ausser ein Lauf scheitert wegen eines
  klaren, reproduzierbaren Paketfehlers. Melde jede Aenderung.
- Keine fehlenden Nachrichten oder Assets erfinden.

## Quellenwahl

### A — bevorzugt: offizieller ChatGPT-Datenexport

Wenn eine Datei `conversations.json` hochgeladen wurde:

1. Bestimme den zu exportierenden Chat anhand der vom HUMAN genannten
   Conversation-ID oder des exakten Titels. Bei Mehrdeutigkeit frage einmal
   nach der ID bzw. dem exakten Titel.
2. Fuehre zuerst den PRECHECK aus:

```text
python gpt_chat_exporter.py --conversations-json conversations.json --title "EXAKTER TITEL" --output-root . --preflight-approval "<HUMAN-Freigabezeile>" --dry-run
```

3. Pruefe Titel, ID und Nachrichtenzahl.
4. Fuehre denselben Aufruf ohne `--dry-run` aus. Falls hochgeladene Chat-Inputs
   oder erzeugte Outputs gesichert werden sollen, sammle sie vorher in die
   Ordner `INPUTS` und `OUTPUTS` und ergaenze `--inputs-dir INPUTS` bzw.
   `--outputs-dir OUTPUTS`.

### B — Fallback: nur aktueller Modellkontext

Wenn kein offizieller Datenexport vorliegt:

1. Erklaere knapp: Dieser Modus kann ein nutzbares und intern geprueftes Archiv
   erzeugen, aber die Vollstaendigkeit des Originalchats nicht beweisen.
2. Erzeuge anhand von `SOURCE_GPT_TEMPLATE.json` die Datei `SOURCE_GPT.json`.
3. Uebernimm ausschliesslich HUMAN- und ASSISTANT-Nachrichten, die im aktuellen
   Chat sichtbar sind, in ihrer sichtbaren Reihenfolge und ohne Paraphrase.
   Schliesse System-/Developer-Anweisungen, internes Reasoning, Tool-Aufrufe und
   Tool-Ausgaben aus. Nutze fuer sichtbare Zwischenmeldungen des ASSISTANT die
   Phase `commentary`, fuer die normale Antwort `final_answer`.
4. Fuehre zuerst aus:

```text
python gpt_chat_exporter.py --source-json SOURCE_GPT.json --output-root . --preflight-approval "<HUMAN-Freigabezeile>" --dry-run
```

5. Pruefe Titel und Nachrichtenzahl. Fuehre dann denselben Aufruf ohne
   `--dry-run` aus. Sammle tatsaechlich hochgeladene Inputs bei Bedarf in
   `INPUTS`; sammle im Chat erzeugte Outputs bei Bedarf in `OUTPUTS` und
   uebergib die entsprechenden Optionen.

## Gate und Auslieferung

1. Lies die letzte JSON-Ausgabe des Builders und danach `VERIFY_REPORT.json`.
2. Bei `integrity_result: FAIL`: ZIP nicht ausliefern; Ursache beheben und ab
   PRECHECK neu beginnen.
3. Bei `integrity_result: PASS`: Stelle das erzeugte ZIP als anklickbare
   Download-Datei bereit.
4. Melde kompakt:
   - ZIP-Dateiname;
   - Nachrichtenanzahl;
   - Anzahl und Gesamtgroesse der Inputs und Outputs;
   - `integrity_result`;
   - `source_completeness`;
   - fehlende oder nur referenzierte Dateien.
5. Gib `proposed_sidebar_name` aus der Builder-Ausgabe immer unveraendert aus.
   `X_` bedeutet quellenbezogen verifiziert; `U_` bedeutet technisch geprueft,
   aber quellenbezogen nicht beweisbar vollstaendig. Im Modus
   `MODEL_CONTEXT_ONLY` muss der Vorschlag deshalb mit `U_` beginnen.

Der HUMAN laedt das ZIP anschliessend herunter und legt es im von ihm freigegebenen
Zielordner ab. Du selbst kannst diesen lokalen Schritt
nicht ausfuehren.
