# MacActivi mit anderen Programmen verbinden

Jedes KI-Programm, das lokale MCP-Server starten kann, kann über MacActivi deinen Mac bedienen.

## Vorbereitung

1. App [installieren](GEBRAUCHSANWEISUNG.md#1-installieren-und-starten). Sie liegt dann in `/Applications/MacActivi.app`.
2. **Einstellungen → Freigaben:** Bedienungshilfen und Bildschirmaufnahme erlauben.
3. **Einstellungen → MCP:** Schalter einschalten.

Solange der Schalter an ist, kann jedes Programm deines Benutzerkontos den Mac über MacActivi bedienen. Schalte ihn aus, wenn du MCP gerade nicht brauchst.

Das Repo ist privat. Für Befehle mit `dsactivi-2/MacActivi` muss Git auf dem Mac bei GitHub angemeldet sein. Alternativ nimmst du überall den Pfad zu deinem Repo-Ordner.

## Übersicht

| Programm | Weg | Skills dabei |
|---|---|---|
| Claude Code | Plugin | ja |
| ChatGPT-Desktop und Codex | Plugin | ja |
| Hermes | Plugin | ja |
| OpenCode | Konfiguration | ja, über den Ordner |
| Claude Desktop | Konfiguration | einzeln als ZIP hochladen |
| Gemini CLI | Befehl | ja, über den Ordner |
| Cursor, Goose, andere | Konfiguration | je nach Programm |
| ChatGPT im Browser und auf dem Handy | geht nicht | – |

## Claude Code

```sh
claude plugin marketplace add dsactivi-2/MacActivi
claude plugin install macactivi@macactivi
```

Neue Sitzung starten. `/mcp` zeigt den Server, `/plugin` das Plugin.

Entfernen: `claude plugin uninstall macactivi@macactivi`

## ChatGPT-Desktop und Codex

Beide teilen sich die Konfiguration auf dem Mac, einmal einrichten genügt.

```sh
codex plugin marketplace add dsactivi-2/MacActivi
codex plugin add macactivi@macactivi
```

ChatGPT neu starten. `/mcp` im Eingabefeld zeigt verbundene Server.

Ohne Plugin geht es in ChatGPT-Desktop auch so: **Settings → MCP servers → Add server**, Typ **STDIO**, Befehl `/Applications/MacActivi.app/Contents/MacOS/MacActivi`, Argument `mcp`, speichern und **Restart**.

Entfernen: `codex plugin remove macactivi@macactivi`

**ChatGPT im Browser und auf dem Handy** erreicht keine Programme auf deinem Mac. Ein Tunnel ins Internet wäre technisch möglich, davon rate ich ab: Wer ihn erreicht, könnte deinen Mac bedienen.

## Hermes

```sh
hermes plugins install dsactivi-2/MacActivi/plugins/macactivi --enable
```

Das gilt für das gerade aktive Hermes-Profil. Für weitere Profile wiederholst du den Befehl dort.

`hermes plugins list` zeigt das Plugin. `hermes mcp list` zeigt Server aus Plugins nicht an, das ist normal. Die Skills heißen in Hermes `macactivi:macactivi-bedienen` und `macactivi:macactivi-einrichten`.

Entfernen: `hermes plugins remove macactivi`

## OpenCode

In `~/.config/opencode/opencode.json` oder in der `opencode.json` eines Projekts ergänzen:

```json
{
  "mcp": {
    "servers": {
      "macactivi": {
        "type": "local",
        "command": ["/Applications/MacActivi.app/Contents/MacOS/MacActivi", "mcp"]
      }
    }
  },
  "skills": ["/PFAD/ZUM/REPO/plugins/macactivi/skills"]
}
```

Prüfen: `opencode mcp list`. Direkt nach dem Start kann die Liste noch kurz leer sein.

## Claude Desktop

`~/Library/Application Support/Claude/claude_desktop_config.json` öffnen und unter `mcpServers` ergänzen. Den fertigen Text kopierst du in MacActivi unter **Einstellungen → MCP → Konfiguration kopieren**.

```json
{
  "mcpServers": {
    "macactivi": {
      "command": "/Applications/MacActivi.app/Contents/MacOS/MacActivi",
      "args": ["mcp"]
    }
  }
}
```

Claude Desktop ganz beenden und neu starten.

Skills einzeln hochladen: ZIP erzeugen, dann in Claude unter **Plugins → Add → Upload plugin** auswählen (in älteren Versionen **Customize → Skills → +**).

```sh
cd plugins/macactivi/skills
zip -r ~/Desktop/macactivi-bedienen.zip macactivi-bedienen
zip -r ~/Desktop/macactivi-einrichten.zip macactivi-einrichten
```

## Gemini CLI

```sh
gemini mcp add --scope user macactivi /Applications/MacActivi.app/Contents/MacOS/MacActivi mcp
gemini skills link /PFAD/ZUM/REPO/plugins/macactivi/skills/macactivi-bedienen
```

## Cursor

In `~/.cursor/mcp.json` denselben Block wie bei Claude Desktop eintragen.

## Goose

In `~/.config/goose/config.yaml`:

```yaml
extensions:
  macactivi:
    type: stdio
    name: macactivi
    enabled: true
    cmd: /Applications/MacActivi.app/Contents/MacOS/MacActivi
    args: ["mcp"]
    timeout: 300
```

## Funktioniert es?

Bitte das Programm: „Liste mit MacActivi die laufenden Apps auf.“ Kommt eine Liste, stehen Verbindung und Freigaben. Sonst hilft die Fehlerbehebung in der [Gebrauchsanweisung](GEBRAUCHSANWEISUNG.md#15-fehlerbehebung).

## Stand der Prüfung (25.12.2026)

| Programm | Geprüft |
|---|---|
| Hermes 1.0.8 | Plugin mit beiden Skills geladen, Verbindung steht, 11 Tools gefunden |
| OpenCode 2.6.7 | Server verbunden, beide Skills erkannt |
| Codex 0.180.0 | Plugin installiert, Server und Skills eingetragen, noch kein Aufruf aus einem Chat |
| Claude Code 2.1.358 | Plugin installiert, Server und Skills eingetragen, noch kein Aufruf aus einem Chat |
| ChatGPT-Desktop, Claude Desktop, Gemini CLI, Cursor, Goose | nach Doku oder Hilfetext beschrieben, nicht ausprobiert |
