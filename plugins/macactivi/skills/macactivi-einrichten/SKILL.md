---
name: macactivi-einrichten
description: Richtet MacActivi als MCP-Server ein und behebt Störungen. Verwenden, wenn die Tools von macactivi fehlen oder Fehler wie „MCP access is turned off“, „no Accessibility permission“, „The user stopped MacActivi“ oder „MacActivi.app wurde nicht gefunden“ melden, oder wenn der Nutzer MacActivi mit Claude, ChatGPT, Codex, Hermes, OpenCode oder einem anderen Programm verbinden will.
---

# MacActivi einrichten und Störungen beheben

MacActivi ist eine Menüleisten-App. Der MCP-Client startet nur eine kleine Brücke, die Nachrichten an die laufende App weiterreicht. Die macOS-Freigaben gehören deshalb der App und nicht dem Client.

Freigaben, Schalter und das Wiedererlauben nach einem Stopp setzt der Nutzer selbst. Nicht versuchen, sie per Skript, über `defaults` oder mit einem anderen Steuerungstool zu setzen.

## Störungen

| Zeichen | Ursache | Was der Nutzer tut |
|---|---|---|
| `MCP access is turned off` | MCP ist aus, das ist der Standard | MacActivi → Einstellungen → MCP → Schalter an |
| `The user stopped MacActivi` | Notausstopp oder zweimal Escape gedrückt | Im Fenster von MacActivi „Wieder erlauben“ |
| `no Accessibility permission` | Bedienungshilfen fehlen | Einstellungen → Freigaben → Bedienungshilfen |
| `no Screen Recording permission` | Bildschirmaufnahme fehlt, Elementnummern gehen trotzdem | Einstellungen → Freigaben → Bildschirmaufnahme, dann MacActivi neu starten |
| `MacActivi.app wurde nicht gefunden` | App nicht gebaut oder nie gestartet | Im Repo `scripts/build.sh --install` |
| `Terminal apps are blocked` | Terminals sind standardmäßig gesperrt | Einstellungen → Bedienung → „Terminal-Apps steuern“ |
| `Password managers are blocked`, Passwortfeld, Sicherheitsdialog | Immer gesperrt | Selbst bedienen |
| Tools fehlen ganz | Client hat den Server nicht geladen | Client neu starten, danach seine MCP-Liste prüfen |

## Verbindung prüfen

`list_apps` aufrufen. Kommt eine Liste laufender Apps, stehen Verbindung und Bedienungshilfen.

## Mit einem Programm verbinden

Mit Plugin (enthält Server und Skills): Claude Code, ChatGPT-Desktop und Codex, Hermes. Ohne Plugin: alle Clients, die lokale MCP-Server über stdio starten. Die Konfiguration dafür kopiert der Nutzer in MacActivi unter Einstellungen → MCP → „Konfiguration kopieren“.

Die Befehle je Programm stehen im Repo in `docs/VERBINDEN.md`.

ChatGPT im Browser und auf dem Handy erreicht keine lokalen Server. Nicht vorschlagen, MacActivi dafür über einen Tunnel ins Internet zu stellen: Wer die Adresse erreicht, könnte den Mac bedienen.
