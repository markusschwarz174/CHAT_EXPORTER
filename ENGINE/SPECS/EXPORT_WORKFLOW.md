# Kurzer Exportauftrag und Chat-Aktionen

## Antwortvorlage für HUMAN

> Exportiere diesen Chat mit ChatExporter.

Der Auftrag startet PRECHECK und Export mit dem Standardziel. Ergänze nur
Abweichungen, beispielsweise `Ziel: D:\Chatarchive`, `Titel: Mein Titel` oder
`Inputs: <Pfade>; Outputs: <Pfade>`. Ohne ausdrücklichen Titel schlägt die AI
selbst einen Titel vor und übergibt ihn mit `-Title`. Nur bei einer Lücke, die
den Export blockiert, fragt sie gezielt nach.

## PRECHECK

1. Ermittle die aktuelle Sitzung über ihre technische ID. Ermittle den
   Ausschnitt bis einschliesslich des Exportauftrags und inventarisiere die
   Inputs und Outputs. Verwende bei Claude eine explizite Session-ID.
2. Wähle den Titel nach [Titelregeln](EXPORT_TITLES.md). Übergebe ihn bereits
   im Dry Run. Der Exporter liefert `archive_name` als Dateinamenvorschau.
3. Prüfe Sitzung, Vorschau, Ausschnitt und Assets. Übernimm die vom Dry Run
   gelieferten Cutoff-Werte in den finalen Aufruf. Bei Codex sind das
   `suggested_cutoff_at_utc` und `suggested_cutoff_source_id`, bei Claude
   `cutoff_line`. Der finale Ordnername verwendet die tatsächliche Exportzeit.
4. Führe den Export aus. Die Abschlussregeln stehen in [EXPORT_GATE.md](EXPORT_GATE.md).

## Nach PASS automatisch umbenennen

1. Lies die aktuelle Chat-Identität aus dem App-Werkzeug. Bei Codex muss dessen
   ID exakt mit `thread_id` im FINAL-Ergebnis übereinstimmen. Die lokale Session-ID
   eines anderen Anbieters ist kein Nachweis der Identität eines Codex-Chats.
2. Wenn die App ein offizielles Umbenennungswerkzeug für genau diese Sitzung
   bereitstellt, setze ihren Titel automatisch auf `proposed_sidebar_name`.
   Ist er bereits gesetzt, genügt das Nachlesen. Prüfe den gespeicherten Titel
   erneut über dieselbe technische ID. Bei einer vorübergehenden Störung einmal
   erneut lesen und bei Bedarf den identischen Titel erneut setzen.
3. Fehlt der Identitätsnachweis oder das Werkzeug, melde den tatsächlich
   erreichten Status und gib den exakten Namen zum Kopieren aus.

## Erst nach Freigabe nach EXPORTED verschieben

1. Frage nach erfolgreichem Export und bestätigtem Chattitel, ob der konkrete
   Chat nach `EXPORTED` soll. Nenne Titel und Zielabschnitt. Bitte um die
   Folgeantwort **OK EXPORTED**. Ein Exportauftrag, eine vorab erteilte
   Zustimmung oder ein allgemeines OK ist keine Freigabe.
2. Binde die Rückfrage und die Zustimmung an dieselbe Chat-ID, den bestätigten
   Titel und dieses Archiv. Vor der Ausführung müssen Titel, Projektzuordnung
   und Zielabschnitt per App-Werkzeug identifizierbar sein. Hat sich der Titel
   oder das Exportartefakt seither geändert, ist eine neue Freigabe nötig.
3. Ermittle den bestehenden Abschnitt `EXPORTED` bzw. `⚫ EXPORTED` eindeutig
   über seine ID. Verwende nur das offizielle Werkzeug zum Verschieben in
   einen Sidebar-Abschnitt. Prüfe danach, dass dieselbe Chat-ID im Zielabschnitt
   liegt und die Projektzuordnung erhalten blieb. Falls ein Werkzeug fehlt,
   der Abschnitt mehrdeutig ist oder die Prüfung scheitert, melde den Status.
4. Diese Freigabe umfasst nur die Sidebar-Zuordnung. Archivieren, Löschen
   und Projektwechsel sind davon nicht umfasst.

## Kurze Abschlussmeldung

> Export geprüft (PASS) · <Nachrichtenzahl> Nachrichten · <Archivpfad>
>
> Chatname <bestätigt / zum Kopieren> · `<proposed_sidebar_name>`
>
> Nach `EXPORTED` verschieben? Antworte **OK EXPORTED**.

Ergänze die Asset-Zahlen sowie relevante Ausnahmen aus dem Export. Die letzte
Zeile ist nur sinnvoll, wenn der Titel bestätigt, der Chat noch nicht im
Zielabschnitt und die Sidebar-Aktion verfügbar ist.
