# CHAT_EXPORTER — verbindliches Gate

## Ziel

Ein Export ist erst abgeschlossen, wenn `VERIFY_REPORT.json` den Wert `PASS`
enthaelt. Eine erzeugte Datei oder ein vorhandener Archivordner allein ist kein
Erfolg.

## Zustandsfolge

Der Export wird vom [PREFLIGHT](PREFLIGHT_CHAT_EXPORTER.md) nach der
HUMAN-Freigabe gestartet.

```text
PREFLIGHT (HUMAN-OK + Zielordner) -> PRECHECK -> EXPORT -> VERIFY -> PASS -> ABSCHLUSSMELDUNG
                    ^           |
                    |--- FAIL --|
```

Bei `FAIL` gilt zwingend:

1. keine Erfolgsmeldung und kein `X_`-Namensvorschlag;
2. `VERIFY_REPORT.json` lesen und die konkrete Ursache beheben;
3. zum PRECHECK zurueckkehren;
4. den gesamten Export erneut ausfuehren;
5. erst nach einem neuen `PASS` abschliessen.

`CHAT_EXPORTER.ps1` fuehrt die Verifikation bei jedem finalen Codex- und
Claude-Export automatisch aus. Ein manueller spaeterer Kontrollschritt ist
nicht mehr Teil des Normalablaufs. Der Modus `Verify` bleibt nur fuer erneute
Integritaetskontrollen bestehender Archive erhalten.

Fuer Codex gelten zwei getrennte Auswahlpolitiken: direkte Benutzerchats
verwenden `HUMAN_VISIBLE_MAIN_THREAD_V1`; mit dem Orchestrator erstellte
Arbeitschats verwenden ausschliesslich im Opt-in-Modus
`ORCHESTRATED_WORK_CHAT_V1`. Delegationen werden dabei als `orchestrator`
archiviert. Eine Umdeutung zur Rolle `user` ist ein Gate-Fehler.

## Sichtbarer Abschluss

Die AI muss die JSON-Ausgabe des Exporters auswerten. Nur wenn gleichzeitig
`gate = FINAL` und `result = PASS` vorliegen, muss sie den dort enthaltenen Wert
`proposed_sidebar_name` unveraendert an HUMAN ausgeben. Fehlt dieser Wert, ist
der Export nicht abgeschlossen.

## Aktionen in der Chatübersicht

Nach FINAL/PASS führt die AI die [Chat-Aktionen](EXPORT_WORKFLOW.md) aus.
Der Exporter liefert `thread_id` zur Zuordnung und den finalen Chatnamen.
Die AI benennt den verifizierten Chat automatisch um, sofern das offizielle
App-Werkzeug verfügbar ist. Das Verschieben folgt erst nach der separaten,
nachträglichen Freigabe **OK EXPORTED**.
