# PREFLIGHT CHAT EXPORTER

`PREFLIGHT CHAT EXPORTER` startet diese Routine im zu exportierenden Chat.
Der direkte Aufruf `CHAT_EXPORTER`, der bisherige Auftrag «Exportiere diesen
Chat mit ChatExporter» und alte Verweise auf einen Export-Startprompt führen
ebenfalls zuerst hierher. Ein bereits genannter Zielordner ist ein Vorschlag.

## Exportbereitschaft herstellen

1. Ermittle die Identität des aktiven Chats. Prüfe den zugänglichen
   Chatverlauf sowie Aufträge, Zusagen, laufende Prozesse, Übergaben,
   ausstehende Prüfungen und Freigaben. Prüfe relevante Git-Arbeitsstände,
   Anhänge, Outputs, temporäre Arbeitsorte und den zugänglichen Zwischenspeicher.
   Kennzeichne fehlenden Zugriff oder fehlende Belege als **UNKLAR**.
2. Erledige zulässige, reversible Schritte selbst. Prüfe Ergebnisse, sichere
   benötigte Zwischenstände und bereite für Arbeit, die offen bleiben soll,
   eine konkrete Übergabe mit Ziel und nächstem Schritt vor. Wenn wichtige
   Inhalte fehlen oder ihr Stand sich noch ändern kann, behebe den Blocker,
   soweit möglich. Eine dauerhaft gesicherte Übergabe kann offene Arbeit ablösen.
3. Bündele die Entscheidungen, die HUMAN braucht. Liste zum Beispiel jeden
   PINWALL-Punkt mit seinem Wortlaut, seinem Ziel und der empfohlenen Aktion.
   Gib bei Bedarf die Alternative an, ihn als offene Übergabe im Archiv zu
   sichern. Nenne pro Punkt ausdrücklich die Aktion, die ein einfaches
   **OK** bestätigt. Verlange nur bei einem echten Blocker vorab eine Klärung.

## Einmal freigeben

Bitte im selben Chat um genau eine Antwort in dieser Form:

```text
OK – Zielordner: <vollständiger Pfad>
```

HUMAN kann Abweichungen in weiteren Zeilen derselben Antwort festlegen.
Verwende ausschliesslich die tatsächliche Antwort von HUMAN nach deinem
Vorschlag. Binde sie an denselben Chat, den vorgeschlagenen Stand und den
in der Antwort genannten Zielordner. Bei neuen wesentlichen Änderungen
oder einer unklaren Freigabe kläre nur den betroffenen Punkt.

Führe die bestätigten Aktionen aus und überprüfe sie. Prüfe beim lokalen
Export den Zielordner und die Schreibberechtigung. Wenn die Exportbereitschaft
hergestellt ist, übergib an [EXPORT_WORKFLOW.md](EXPORT_WORKFLOW.md) und den
passenden internen Export-Startprompt. Übergib dem lokalen Einstiegsscript
bei PRECHECK und beim finalen Lauf den bestätigten Modus über `-ExportMode`
und die wörtliche erste Freigabezeile über `-Approval`. Das Ziel stammt aus
dieser Zeile. Die Nachprüfung und ein Wiederanlauf innerhalb derselben
unveränderten Freigabe brauchen kein zweites OK.

## Ergebnis

Melde den Exportstatus mit Archivpfad und Exportgrenze. Melde separat
**Löschbereit: JA / NEIN / UNKLAR** mit Grund. Ein JA erfordert ein am Ziel
geprüftes, vollständiges Archiv sowie gesicherte oder nachweislich übergebene
benötigte Arbeitsstände. Bei einem Fehler nenne Befund, belegte Ursache
und offenen Punkt. Für die Verschiebung nach EXPORTED gilt das spätere
**OK EXPORTED** aus dem Export-Workflow. Eine Löschung erfordert eine
separate Freigabe.
