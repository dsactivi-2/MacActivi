# SkY-REA

Menüleisten-App für den Mac: Du sagst oder schreibst, was zu tun ist, und ein Modell deiner Wahl bedient die Apps. Nur für die Eigennutzung.

## Bauen und starten

```sh
scripts/build.sh              # baut und signiert dist/SkY-REA.app
open dist/SkY-REA.app
scripts/test.sh               # Tests ohne Netz
scripts/test.sh --live        # zusätzlich Spracherkennung und ein Lauf mit Ollama (qwen2.5:7b-instruct)
```

Es reichen die Command Line Tools mit dem SDK 26.5. Ab SDK 27 braucht SwiftUI ein Makro-Plugin, das nur mit Xcode kommt. Die Skripte wählen das SDK selbst.

Beim ersten Start unter **Einstellungen → Freigaben** erlauben:

| Freigabe | Wofür |
|---|---|
| Bedienungshilfen | Apps lesen und bedienen (Pflicht) |
| Bildschirmaufnahme | Screenshots für Modelle, die Bilder lesen |
| Mikrofon | Sprachsteuerung |

## Bedienung

- **⌥ Leertaste** kurz drücken: Fenster öffnen oder schließen. Gedrückt halten: sprechen, beim Loslassen geht es los.
- **Zweimal Escape** hält alles an, auch MCP-Programme.
- Während eine Aufgabe läuft, kannst du Hinweise nachschicken.
- Der Modellname oben im Fenster wechselt zwischen eingerichteten Modellen. Ein Wechsel beginnt eine neue Unterhaltung.

## Modelle

Anthropic, OpenAI, Google Gemini, OpenRouter und jeder lokale Server mit OpenAI-kompatibler Schnittstelle (Ollama, LM Studio). API-Keys liegen im Schlüsselbund. Das Modell muss Tool-Aufrufe beherrschen.

An das Modell gehen der Text der Oberfläche und die Screenshots der bedienten Fenster. Bei lokalen Modellen bleibt alles auf dem Mac, außer bei Ollama-Modellen mit „cloud“ im Namen. Sprache wird immer lokal erkannt.

Ollama kürzt zu lange Anfragen stillschweigend. Wirkt ein lokales Modell vergesslich, hilft `OLLAMA_CONTEXT_LENGTH=32768` beim Start von Ollama.

## MCP

Unter **Einstellungen → MCP** einschalten und die Konfiguration kopieren. Der Client startet `SkyREA mcp`, das nur Nachrichten an die laufende App weiterreicht. Unterstützt werden die Revision 2026-07-28 und ältere ab 2024-11-05.

Solange MCP an ist, kann jedes Programm deines Benutzerkontos den Mac über SkY-REA bedienen.

## Gesperrte Ziele

Es gibt keine Rückfragen vor einzelnen Aktionen, nur eine feste Sperrliste (`Sources/SkyREACore/Policy.swift`): Passwort-Manager, Sicherheitsdialoge von macOS, Passwortfelder und SkY-REA selbst. Terminal-Apps sind gesperrt, bis du sie in den Einstellungen freigibst.

## Aufbau

| Datei | Inhalt |
|---|---|
| `Agent.swift` | Schleife aus Modellantwort und Tool-Aufrufen, Systemprompt |
| `Provider.swift`, `Wire.swift` | Anbieter und ihre drei Nachrichtenformate |
| `Computer.swift` | Führt die Tools an echten Apps aus |
| `TreeReader.swift`, `Tree.swift` | Oberfläche als nummerierte Liste, danach nur Änderungen |
| `Screenshot.swift`, `Input.swift`, `Keys.swift` | Fensterbild, Maus und Tastatur |
| `MCPServer.swift`, `Socket.swift` | MCP und die Verbindung zur App |
| `Dictation.swift` | Spracherkennung |
| `Sources/SkyREA/` | Fenster, Einstellungen, Kurzbefehle |
