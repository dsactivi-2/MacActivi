---
name: sky-rea-einrichten
description: Richtet SkY-REA als MCP-Server ein und behebt Störungen. Verwenden, wenn die Tools von sky-rea fehlen oder Fehler wie „MCP access is turned off“, „no Accessibility permission“, „The user stopped SkY-REA“ oder „SkY-REA.app wurde nicht gefunden“ melden, oder wenn der Nutzer SkY-REA mit Claude, ChatGPT, Codex, Hermes, OpenCode oder einem anderen Programm verbinden will.
---

# SkY-REA einrichten und Störungen beheben

SkY-REA ist eine Menüleisten-App. Der MCP-Client startet nur eine kleine Brücke, die Nachrichten an die laufende App weiterreicht. Die macOS-Freigaben gehören deshalb der App und nicht dem Client.

Freigaben, Schalter und das Wiedererlauben nach einem Stopp setzt der Nutzer selbst. Nicht versuchen, sie per Skript, über `defaults` oder mit einem anderen Steuerungstool zu setzen.

## Störungen

| Zeichen | Ursache | Was der Nutzer tut |
|---|---|---|
| `MCP access is turned off` | MCP ist aus, das ist der Standard | SkY-REA → Einstellungen → MCP → Schalter an |
| `The user stopped SkY-REA` | Notausstopp oder zweimal Escape gedrückt | Im Fenster von SkY-REA „Wieder erlauben“ |
| `no Accessibility permission` | Bedienungshilfen fehlen | Einstellungen → Freigaben → Bedienungshilfen |
| `no Screen Recording permission` | Bildschirmaufnahme fehlt, Elementnummern gehen trotzdem | Einstellungen → Freigaben → Bildschirmaufnahme, dann SkY-REA neu starten |
| `SkY-REA.app wurde nicht gefunden` | App nicht gebaut oder nie gestartet | Im Repo `scripts/build.sh --install` |
| `Terminal apps are blocked` | Terminals sind standardmäßig gesperrt | Einstellungen → Bedienung → „Terminal-Apps steuern“ |
| `Password managers are blocked`, Passwortfeld, Sicherheitsdialog | Immer gesperrt | Selbst bedienen |
| Tools fehlen ganz | Client hat den Server nicht geladen | Client neu starten, danach seine MCP-Liste prüfen |

## Verbindung prüfen

`list_apps` aufrufen. Kommt eine Liste laufender Apps, stehen Verbindung und Bedienungshilfen.

## Mit einem Programm verbinden

Mit Plugin (enthält Server und Skills): Claude Code, ChatGPT-Desktop und Codex, Hermes. Ohne Plugin: alle Clients, die lokale MCP-Server über stdio starten. Die Konfiguration dafür kopiert der Nutzer in SkY-REA unter Einstellungen → MCP → „Konfiguration kopieren“.

Die Befehle je Programm stehen im Repo in `docs/VERBINDEN.md`.

ChatGPT im Browser und auf dem Handy erreicht keine lokalen Server. Nicht vorschlagen, SkY-REA dafür über einen Tunnel ins Internet zu stellen: Wer die Adresse erreicht, könnte den Mac bedienen.
