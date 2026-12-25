# MacActivi

Menüleisten-App für den Mac: Du schreibst oder sagst, was zu tun ist, und ein Modell deiner Wahl bedient die Apps. Andere KI-Programme können MacActivi über MCP mitbenutzen. Nur für die Eigennutzung.

- **Freie Modellwahl:** Anthropic, OpenAI, Google Gemini, OpenRouter oder lokal mit Ollama und LM Studio
- **Selbsttest:** Jedes neue Modell wird mit gemalten Bildern getestet und kalibriert, damit Klicks sitzen
- **Text, Sprache oder MCP:** Fenster per Kurzbefehl, lokale Spracherkennung, MCP-Server für Claude, ChatGPT, Hermes und andere
- **Hintergrundbedienung:** Klicks auf Elemente, Text und Menüs gehen meist, ohne dass die App nach vorn kommt
- **Notausstopp:** eine Taste (⌃⌥ Escape) oder zweimal Escape hält alles an
- **Feste Sperrliste:** Passwort-Manager, Passwortfelder und Sicherheitsdialoge bleiben tabu

## Schnellstart

Voraussetzungen: macOS 26 oder neuer, Command Line Tools mit dem SDK 26.5.

```sh
scripts/dmg.sh                # baut und signiert die App und packt sie in eine DMG
open dist/MacActivi.dmg       # MacActivi auf „Programme“ ziehen, dann von dort öffnen
```

1. **Einstellungen → Freigaben:** Bedienungshilfen und Bildschirmaufnahme erlauben, danach MacActivi neu starten.
2. **Einstellungen → Modell:** Anbieter wählen, API-Key einfügen, „Laden“ klicken, Modell anklicken.
3. **⌃⌥ Leertaste** drücken und einen Auftrag schreiben, zum Beispiel: „Öffne Notizen und lege eine Einkaufsliste mit Milch und Brot an.“

## Dokumentation

| Datei | Inhalt |
|---|---|
| [Gebrauchsanweisung](docs/GEBRAUCHSANWEISUNG.md) | Jede Funktion einzeln, Einstellungen, Datenschutz, Fehlerbehebung |
| [Verbinden](docs/VERBINDEN.md) | Claude, ChatGPT, Codex, Hermes, OpenCode, Cursor, Gemini CLI und Goose anschließen |
| [AGENTS.md](AGENTS.md) | Regeln und Aufbau für alle, die am Code arbeiten |

## Plugin und Skills

`plugins/macactivi` enthält den MCP-Server und zwei Skills: `macactivi-bedienen` (Apps steuern) und `macactivi-einrichten` (Verbindung und Störungen). Für Claude Code:

```sh
claude plugin install macactivi --marketplace dsactivi-2/MacActivi
```

Alle anderen Programme stehen unter [Verbinden](docs/VERBINDEN.md).

## Entwickeln

```sh
scripts/build.sh          # baut dist/MacActivi.app
scripts/test.sh           # Tests ohne Netz
scripts/selftest.sh       # prüft Bedienung, Sperrliste und Notausstopp am echten Bildschirm
scripts/test.sh --live    # zusätzlich Spracherkennung und ein Lauf mit Ollama (gemma4:31b-cloud)
```

Ab SDK 27 braucht SwiftUI ein Makro-Plugin, das nur mit Xcode kommt. Die Skripte wählen deshalb ohne Xcode das SDK 26.5.
