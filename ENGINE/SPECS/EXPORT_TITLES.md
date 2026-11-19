# Titel für Exportdateien

Die AI formuliert den Titel aus dem Inhalt des exportierten Ausschnitts. Die
Builder machen daraus einen portablen Archivnamen und ergänzen Anbieter,
Startdatum und Exportzeit. Der aktuelle App-Titel ist ein Hinweis.

1. Benenne das konkrete Thema oder Artefakt und das wichtigste Ergebnis
   beziehungsweise Vorhaben. Wenn ein Ansatz verworfen wurde, bevorzuge das
   Ergebnis, das am Cutoff tatsächlich gilt. Offene Untersuchungen bleiben als
   solche erkennbar.
2. Bevorzuge drei bis sieben Wörter in der Sprache des Chats. Behalte
   Produktnamen, Dateitypen und bedeutungstragende Abkürzungen. Ersetze
   allgemeine Ausdrücke wie «Frage», «Anpassungen» oder «Chat exportieren»
   durch konkrete Begriffe, soweit der Inhalt sie hergibt.
3. Verwende keine Namen von Privatpersonen, Zugangsdaten, absoluten Pfade,
   Sitzungs-IDs oder undurchsichtigen internen Kennungen. Übernimm keine
   Statuspräfixe oder bereits vorhandenen Exportzeitstempel in den Titel.
4. Übergib den Titel als Text mit `-Title`. Der Builder liefert den
   `archive_name` für die Vorschau. Prüfe, ob er auch ohne Chatkontext
   verständlich und von ähnlichen Exporten unterscheidbar ist.

[Golden Examples](../TESTS/GOLDEN_EXPORT_TITLES.json) enthalten synthetische
Fälle. Für eine inhaltliche Probe zunächst nur `context` und `app_title`
lesen und einen Titel wählen. Danach den normalisierten Titel mit `expected`
vergleichen. Eine fachlich gleichwertige Abweichung wird begründet beurteilt.
Der automatisierte Test prüft den technischen Namensanteil separat über
`reference_title` und `expected`.
