# Orchestrierte Codex-Arbeitschats

Dieser Modus exportiert lokale Codex-Chats, die mit dem offiziellen
Orchestrator als `agent_created_thread` angelegt wurden. Er ist bewusst vom
Standardmodus getrennt: Eine Delegation ist keine direkte HUMAN-Nachricht und
darf nicht nachtraeglich als solche ausgegeben werden.

Nach der HUMAN-Freigabe im PREFLIGHT lautet der interne Aufruf:

```powershell
.\CHAT_EXPORTER.ps1 -Mode Preflight -ExportMode CodexOrchestratedArchive -Approval '<HUMAN-Freigabezeile>' `
  -Source AKTUELL `
  -Title 'Inhaltlicher Titel' `
  -DryRun
```

Der Modus erkennt ausschliesslich belegte `create_thread`- und
`send_message_to_thread`-Lieferungen im kanonischen `<codex_delegation>`-Format.
Sie erscheinen im normalisierten Transkript mit der Rolle `orchestrator`, der
Phase `delegation`, der Quell-Thread-ID und dem unveraenderten Auftragstext.
Direkte HUMAN-Nachrichten, die spaeter im Arbeitschat geschrieben wurden,
bleiben als `user` erhalten. Assistant-Nachrichten werden wie im Standardmodus
auf `commentary` und `final_answer` begrenzt.

Die Auswahlpolitik `ORCHESTRATED_WORK_CHAT_V1` ist opt-in. Der Standardmodus
`CodexArchive` akzeptiert weiterhin nur `user` und `chatgpt_handoff` als
Hauptthread-Quellen. Dadurch kann ein Arbeitschat nicht versehentlich mit
falscher HUMAN-Provenienz exportiert werden.
