# SkY-REA mit anderen Programmen verbinden

Jedes KI-Programm, das lokale MCP-Server starten kann, kann über SkY-REA deinen Mac bedienen.

## Vorbereitung

1. App installieren: `scripts/build.sh --install`. Sie liegt dann in `/Applications/SkY-REA.app`.
2. **Einstellungen → Freigaben:** Bedienungshilfen und Bildschirmaufnahme erlauben.
3. **Einstellungen → MCP:** Schalter einschalten.

Solange der Schalter an ist, kann jedes Programm deines Benutzerkontos den Mac über SkY-REA bedienen. Schalte ihn aus, wenn du MCP gerade nicht brauchst.

Das Repo ist privat. Für Befehle mit `dsactivi-2/Sky-REA` muss Git auf dem Mac bei GitHub angemeldet sein. Alternativ nimmst du überall den Pfad zu deinem Repo-Ordner.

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
claude plugin marketplace add dsactivi-2/Sky-REA
claude plugin install sky-rea@sky-rea
```

Neue Sitzung starten. `/mcp` zeigt den Server, `/plugin` das Plugin.

Entfernen: `claude plugin uninstall sky-rea@sky-rea`

## ChatGPT-Desktop und Codex

Beide teilen sich die Konfiguration auf dem Mac, einmal einrichten genügt.

```sh
codex plugin marketplace add dsactivi-2/Sky-REA
codex plugin add sky-rea@sky-rea
```

ChatGPT neu starten. `/mcp` im Eingabefeld zeigt verbundene Server.

Ohne Plugin geht es in ChatGPT-Desktop auch so: **Settings → MCP servers → Add server**, Typ **STDIO**, Befehl `/Applications/SkY-REA.app/Contents/MacOS/SkyREA`, Argument `mcp`, speichern und **Restart**.

Entfernen: `codex plugin remove sky-rea@sky-rea`

**ChatGPT im Browser und auf dem Handy** erreicht keine Programme auf deinem Mac. Ein Tunnel ins Internet wäre technisch möglich, davon rate ich ab: Wer ihn erreicht, könnte deinen Mac bedienen.

## Hermes

```sh
hermes plugins install dsactivi-2/Sky-REA/plugins/sky-rea --enable
```

Das gilt für das gerade aktive Hermes-Profil. Für weitere Profile wiederholst du den Befehl dort.

`hermes plugins list` zeigt das Plugin. `hermes mcp list` zeigt Server aus Plugins nicht an, das ist normal. Die Skills heißen in Hermes `sky-rea:sky-rea-bedienen` und `sky-rea:sky-rea-einrichten`.

Entfernen: `hermes plugins remove sky-rea`

## OpenCode

In `~/.config/opencode/opencode.json` oder in der `opencode.json` eines Projekts ergänzen:

```json
{
  "mcp": {
    "servers": {
      "sky-rea": {
        "type": "local",
        "command": ["/Applications/SkY-REA.app/Contents/MacOS/SkyREA", "mcp"]
      }
    }
  },
  "skills": ["/PFAD/ZUM/REPO/plugins/sky-rea/skills"]
}
```

Prüfen: `opencode mcp list`. Direkt nach dem Start kann die Liste noch kurz leer sein.

## Claude Desktop

`~/Library/Application Support/Claude/claude_desktop_config.json` öffnen und unter `mcpServers` ergänzen. Den fertigen Text kopierst du in SkY-REA unter **Einstellungen → MCP → Konfiguration kopieren**.

```json
{
  "mcpServers": {
    "sky-rea": {
      "command": "/Applications/SkY-REA.app/Contents/MacOS/SkyREA",
      "args": ["mcp"]
    }
  }
}
```

Claude Desktop ganz beenden und neu starten.

Skills einzeln hochladen: ZIP erzeugen, dann in Claude unter **Plugins → Add → Upload plugin** auswählen (in älteren Versionen **Customize → Skills → +**).

```sh
cd plugins/sky-rea/skills
zip -r ~/Desktop/sky-rea-bedienen.zip sky-rea-bedienen
zip -r ~/Desktop/sky-rea-einrichten.zip sky-rea-einrichten
```

## Gemini CLI

```sh
gemini mcp add --scope user sky-rea /Applications/SkY-REA.app/Contents/MacOS/SkyREA mcp
gemini skills link /PFAD/ZUM/REPO/plugins/sky-rea/skills/sky-rea-bedienen
```

## Cursor

In `~/.cursor/mcp.json` denselben Block wie bei Claude Desktop eintragen.

## Goose

In `~/.config/goose/config.yaml`:

```yaml
extensions:
  sky-rea:
    type: stdio
    name: sky-rea
    enabled: true
    cmd: /Applications/SkY-REA.app/Contents/MacOS/SkyREA
    args: ["mcp"]
    timeout: 300
```

## Funktioniert es?

Bitte das Programm: „Liste mit SkY-REA die laufenden Apps auf.“ Kommt eine Liste, stehen Verbindung und Freigaben. Sonst hilft die Fehlerbehebung in der [Gebrauchsanweisung](GEBRAUCHSANWEISUNG.md#15-fehlerbehebung).

## Stand der Prüfung (25.12.2026)

| Programm | Geprüft |
|---|---|
| Hermes 1.0.8 | Plugin mit beiden Skills geladen, Verbindung steht, 11 Tools gefunden |
| OpenCode 2.6.7 | Server verbunden, beide Skills erkannt |
| Codex 0.180.0 | Plugin installiert, Server und Skills eingetragen, noch kein Aufruf aus einem Chat |
| Claude Code 2.1.358 | Plugin installiert, Server und Skills eingetragen, noch kein Aufruf aus einem Chat |
| ChatGPT-Desktop, Claude Desktop, Gemini CLI, Cursor, Goose | nach Doku oder Hilfetext beschrieben, nicht ausprobiert |
