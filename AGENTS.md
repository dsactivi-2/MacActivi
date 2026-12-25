# AGENTS.md – MacActivi

Menüleisten-App für macOS in Swift. Ein Modell bedient Apps über Accessibility, Screenshots und synthetische Eingaben. Antworte auf Deutsch, Code-Kommentare und Texte für Modelle bleiben Englisch, Texte in der Oberfläche Deutsch.

## Befehle

```sh
scripts/build.sh             # Release-Build, signiert, dist/MacActivi.app
scripts/dmg.sh               # dist/MacActivi.dmg zum Installieren, öffnet kurz ein Finder-Fenster
scripts/build.sh --install   # ersetzt zusätzlich /Applications/MacActivi.app und startet sie: nur nach Freigabe
scripts/test.sh              # Pflicht vor jedem Commit
scripts/test.sh --live       # Spracherkennung, Kalibrierung und Lauf über Ollama, optional mit Modellname
scripts/selftest.sh          # Tools, Sperrliste, Passwortfelder, Notausstopp am echten Bildschirm
claude plugin validate --strict plugins/macactivi
hermes plugins validate plugins/macactivi
```

Nicht direkt `swift build` oder `swift test` verwenden. Ohne Xcode fehlen dem SDK 27 die SwiftUI-Makros, und SwiftPM findet die Test-Makros nicht zuverlässig. Die Skripte setzen SDK und Plugin-Pfad.

## Aufbau

| Pfad | Aufgabe |
|---|---|
| `Sources/MacActiviCore/Agent.swift` | Schleife aus Modellantwort und Tool-Aufrufen, Systemprompt |
| `Sources/MacActiviCore/Provider.swift`, `Wire.swift` | Anbieter, HTTP und drei Nachrichtenformate (Anthropic Messages, OpenAI Responses, Chat Completions) |
| `Sources/MacActiviCore/Calibration.swift` | Testet ein Modell mit gemalten Bildern und findet heraus, wie es Stellen im Bild angibt |
| `Sources/MacActiviCore/Tools.swift` | Tool-Namen und Schemas, gemeinsam für Modelle und MCP |
| `Sources/MacActiviCore/Computer.swift` | Führt Tools nacheinander an echten Apps aus |
| `Sources/MacActiviCore/TreeReader.swift`, `Tree.swift`, `Element.swift` | Oberfläche als nummerierte Liste und Änderungen dazu |
| `Sources/MacActiviCore/Screenshot.swift`, `Input.swift`, `Keys.swift` | Fensterbild, Maus, Tastatur |
| `Sources/MacActiviCore/Policy.swift` | Feste Sperrliste |
| `Sources/MacActiviCore/MCPServer.swift`, `Socket.swift` | MCP-Protokoll, Unix-Socket und Brücke (`MacActivi mcp`) |
| `Sources/MacActiviCore/Dictation.swift` | Lokale Spracherkennung |
| `Sources/MacActivi/` | Fenster, Einstellungen, Kurzbefehle, Zustand (`AppModel`) |
| `Sources/MacActivi/Logo.swift`, `scripts/icon/` | Logo als Vektor für Icon, Menüleiste und Fenster. `scripts/build.sh` erzeugt daraus das App-Icon |
| `scripts/dmg.sh`, `scripts/dmg/` | DMG und Hintergrund ihres Fensters |
| `plugins/macactivi/` | Plugin mit MCP-Server und Skills |

`MacActiviCore` ist frei von UI und testbar. `MacActivi` läuft mit `MainActor` als Standard-Isolation.

## Regeln, die leicht brechen

- **Sperrliste:** `policy.block` muss greifen, bevor eine App gelesen, geöffnet oder entminimiert wird. Passwortfelder werden nie gelesen oder beschrieben. Lockerungen nur nach Rücksprache.
- **Keine Rückfragen vor Aktionen:** So entschieden. Schutz sind Sperrliste, Systemprompt und Stopp.
- **Verlauf nur anhängen:** Antworten der Modelle unverändert zurücksenden, auch unbekannte Felder (Thinking-Signaturen, `reasoning_details`, `extra_content`). Sonst gibt es Fehler oder der Denkverlauf geht verloren. Ausnahmen sind `ImageLimit` und der kompakte Modus für lokale Modelle.
- **Jeder Tool-Aufruf braucht ein Ergebnis**, auch nach einem Stopp.
- **Lokale Modelle bekommen immer den vollen Zustand**, weil ihre älteren Zustände gekürzt werden.
- **Nach einem Stopp darf nichts mehr ankommen:** vor jeder verändernden Aktion `Task.checkCancellation()`, denn `try?` beim Warten verschluckt den Abbruch.
- **Synthetische Eingaben tragen `Input.marker`.** Ohne Marker würde ein Escape des Agenten den Stopp auslösen.
- **Bilder höchstens 1568 px und 1568 Kacheln.** Größere verkleinert der Anbieter, dann stimmen Klick-Koordinaten nicht mehr.
- **Koordinaten nie ungeprüft als Pixel nehmen:** Jedes Modell hat seinen Maßstab (`PointScale`) aus der Kalibrierung. MCP bleibt bei Pixeln, dort rechnet das andere Programm.
- **Der Test eines Modells sendet nur gemalte Bilder**, nie den Bildschirm. Fehler des Servers sind kein Ergebnis und werden nicht gespeichert.
- **`fastResults` nicht einschalten.** Es verschluckt deutsche Wörter.
- **Neue Einstellung in `Preferences`:** auch in `init(from:)` mit Standardwert lesen, sonst geht sie beim nächsten Start verloren.
- **Ein Gespräch muss immer enden können:** Fehler, Stopp, Modellwechsel und Stille setzen `isConversing` zurück, damit das Mikrofon nicht offen bleibt.
- **MCP ist standardmäßig aus**, und der Socket nimmt nur Prozesse mit derselben Signatur an. Hardened Runtime bleibt an, sonst könnten andere Programme Code einschleusen und die Freigaben mitbenutzen.
- **API-Keys nur im Schlüsselbund**, nie in Einstellungen, Logs oder Fehlermeldungen. Versand nur über https oder an diesen Mac.
- **Fehlertexte doppelt:** `text` ist für das Modell (Englisch), `notice` für den Nutzer (Deutsch).

## Änderungen

- **Tool geändert:** `Tools.swift`, `Computer.perform`, `AppModel.describe`, Tests, `SelfTest.swift`, Skill `macactivi-bedienen` und Gebrauchsanweisung zusammen anpassen.
- **Texte zu `x` und `y` in `Tools.swift` oder die Bilder in `Calibration.swift` geändert:** mit `scripts/test.sh --live` und mindestens zwei Modellen gegenprüfen.
- **Fehlermeldung oder Einstellung umbenannt:** Tabellen in beiden Skills und in der Gebrauchsanweisung nachziehen.
- **Alter Name:** `local.skyrea.*` steht nur noch in `Preferences.takeOver`, `Policy` und der Gebrauchsanweisung. `takeOver` übernimmt Einstellungen und API-Keys aus der Zeit als SkY-REA und bleibt so.
- **Fenster der DMG geändert:** DMG öffnen und ansehen, auch mit eingeblendeten versteckten Dateien (⇧⌘ Punkt). Der Finder merkt sich das vorige Fenster, deshalb zweimal öffnen.
- **Neue Version:** in `scripts/build.sh`, `MCPServer.swift`, `plugins/macactivi/plugin.json` und `plugins/macactivi/.claude-plugin/plugin.json` gleich setzen.
- **Plugin:** `plugin.json` und `mcp.json` folgen Agent Plugins **1.0.0**. Codex und Hermes lehnen andere Schema-Versionen ab.
- Schnittstellen von Anbietern und MCP vor Änderungen in der aktuellen Doku prüfen, nicht aus dem Gedächtnis.
- Keine neuen Abhängigkeiten ohne Begründung. Bisher gibt es keine.

## Testen an echten Apps

- `scripts/test.sh` bedient keine Apps. Dabei soll es bleiben.
- `scripts/selftest.sh` bedient nur seine eigenen Test-Apps, braucht aber Bildschirm und Freigaben. Pflicht nach Änderungen an `Computer`, `TreeReader`, `Input`, `Policy` oder am Stopp. Es holt Fenster nach vorn: vorher ankündigen. „UNGÜLTIG“ heißt, dass etwas fehlschlug, während jemand tippte oder klickte, oder dass jemand Escape drückte. Dann wiederholen.
- Läufe mit echten Apps nur nach Freigabe, in einem neuen leeren Dokument, ohne zu sichern. Danach aufräumen.
- macOS-Freigaben erteilt nur der Nutzer. Nicht per Skript oder Steuerungstool setzen.

## Grenzen

- Kein Code, keine Prompts, Bilder, Töne oder Endpunkte aus fremden Apps übernehmen.
- Keine Secrets, persönlichen Daten oder lokalen Nutzerpfade ins Repo. `dist/` und `.build/` bleiben draußen.
- Conventional Commits, nur eigene Dateien stagen. Push, Release und Installation nur nach Freigabe.
