# Gebrauchsanweisung für MacActivi

MacActivi bedient Apps auf deinem Mac. Du gibst einen Auftrag, ein KI-Modell sieht sich das Fenster an, klickt und tippt, prüft das Ergebnis und meldet sich, wenn es fertig ist.

**Inhalt**

1. [Installieren und starten](#1-installieren-und-starten)
2. [Freigaben](#2-freigaben)
3. [Modell einrichten](#3-modell-einrichten)
4. [Das Fenster](#4-das-fenster)
5. [Aufträge schreiben](#5-aufträge-schreiben)
6. [Mit Sprache steuern](#6-mit-sprache-steuern)
7. [Anhalten](#7-anhalten)
8. [Modell wechseln](#8-modell-wechseln)
9. [Was MacActivi in Apps kann](#9-was-macactivi-in-apps-kann)
10. [Gesperrte Ziele](#10-gesperrte-ziele)
11. [MCP: andere Programme steuern den Mac](#11-mcp-andere-programme-steuern-den-mac)
12. [Alle Einstellungen](#12-alle-einstellungen)
13. [Datenschutz](#13-datenschutz)
14. [Grenzen](#14-grenzen)
15. [Fehlerbehebung](#15-fehlerbehebung)
16. [Aktualisieren und entfernen](#16-aktualisieren-und-entfernen)

## 1. Installieren und starten

Im Repo-Ordner die DMG bauen und öffnen:

```sh
scripts/dmg.sh
open dist/MacActivi.dmg
```

1. Im Fenster **MacActivi** auf den Ordner **Programme** ziehen.
2. Das Laufwerk „MacActivi“ im Finder auswerfen.
3. **MacActivi** aus dem Ordner „Programme“ oder mit Spotlight öffnen.

Beim ersten Bauen fragt macOS, ob das Terminal den Finder steuern darf. Das richtet nur das Fenster der DMG ein. Die DMG ist für diesen Mac gedacht, für andere fehlt die Prüfung durch Apple.

MacActivi hat kein Symbol im Dock, sondern oben in der **Menüleiste** (das A aus zwei Balken).

| Menüpunkt | Wirkung |
|---|---|
| Öffnen | Zeigt das Fenster |
| Neue Unterhaltung | Verwirft den Verlauf und beginnt neu |
| Gespräch starten / beenden | Schaltet das Sprachgespräch ein und aus |
| Notausstopp | Bricht alles ab und sperrt MCP, wie die Notaus-Taste |
| Einstellungen … | Modell, Bedienung, MCP, Freigaben |
| MacActivi beenden | Schließt die App |

**Automatisch starten:** MacActivi startet nicht von selbst mit. Dafür in den Systemeinstellungen unter „Allgemein → Anmeldeobjekte“ hinzufügen.

## 2. Freigaben

Unter **Einstellungen → Freigaben** siehst du, was erlaubt ist. „Erlauben …“ führt zur passenden Stelle in macOS.

| Freigabe | Wofür | Ohne sie |
|---|---|---|
| Bedienungshilfen | Apps lesen und bedienen | Aufträge starten nicht |
| Bildschirmaufnahme | Screenshots | MacActivi arbeitet nur mit der Liste der Bedienelemente |
| Mikrofon | Sprachsteuerung | Nur Texteingabe |

Nach der Bildschirmaufnahme musst du MacActivi beenden und neu starten.

## 3. Modell einrichten

**Einstellungen → Modell**

1. **Anbieter** wählen.
2. **API-Key** einfügen und **Laden** klicken. Der Key landet im Schlüsselbund von macOS.
3. Ein Modell in der Liste anklicken. Bei langen Listen hilft „Suchen“.

| Anbieter | API-Key |
|---|---|
| Anthropic Claude | https://platform.claude.com/settings/keys |
| OpenAI | https://platform.openai.com/api-keys |
| Google Gemini | https://aistudio.google.com/apikey |
| OpenRouter | https://openrouter.ai/settings/keys |
| Lokal (Ollama, LM Studio) | keiner nötig |

Ein Abo von ChatGPT oder Claude ersetzt den API-Key nicht. Die Nutzung über den Key rechnet der Anbieter einzeln ab.

**Lokale Modelle:** Voreingestellt ist Ollama unter `http://localhost:11434/v1`. Für LM Studio oder einen anderen Server trägst du dessen Adresse unter „Server“ ein.

**Welches Modell passt?**

- Es muss Tool-Aufrufe beherrschen. Bei Ollama und OpenRouter zeigt die Liste nur solche Modelle.
- Am besten kann es auch Bilder lesen. „nur Text“ in der Liste heißt: ohne Screenshots.
- Kleine lokale Modelle schaffen einfache Aufträge, bei langen verlieren sie den Faden.

**Modell kann Screenshots lesen:** Der Schalter stellt sich beim Anklicken eines Modells selbst ein. Ist er an, das Modell liest im Test aber keine Bilder, arbeitet MacActivi trotzdem ohne Screenshots.

**Test und Kalibrierung:** Jedes neue Modell wird einmal von selbst getestet, gleich nach dem Auswählen oder spätestens vor dem ersten Auftrag. Es muss eine Funktion aufrufen, eine Zahl lesen und in sechs Bildern einen roten Kreis treffen. Daraus erkennt MacActivi, wie das Modell Stellen im Bild angibt, zum Beispiel in Pixeln oder in einem Raster von 0 bis 1000, und rechnet das um.

| Ergebnis | Bedeutung |
|---|---|
| ist kalibriert | Klicks nach Bildposition sind an. Mindestens fünf von sechs Stellen müssen sitzen |
| trifft nicht genau genug | Klicks nach Bildposition sind aus. Klicks auf erkannte Elemente gehen weiter |
| kann keine Bilder lesen | MacActivi arbeitet mit diesem Modell ohne Screenshots |
| ruft keine Funktionen auf | Das Modell kann keine Apps bedienen, nimm ein anderes |

Das Modell bekommt dabei nur gemalte Bilder, nie deinen Bildschirm. Der Test braucht etwa 8 Anfragen, bei ungenauen Modellen doppelt so viele. Bei Anbietern mit API-Key zählen sie wie normale Anfragen. Scheitert der Test vor einem Auftrag, etwa weil der Server nicht antwortet, steht dein Auftrag wieder im Eingabefeld. Das Ergebnis bleibt gespeichert, **Neu kalibrieren** wiederholt den Test und beginnt eine neue Unterhaltung.

## 4. Das Fenster

**⌃⌥ Leertaste** kurz drücken öffnet das Fenster, noch einmal schließt es. Escape schließt es auch. Du kannst es mit der Maus verschieben.

| Element | Bedeutung |
|---|---|
| Modellname oben links | Zwischen eingerichteten Modellen wechseln |
| Stift oben rechts | Neue Unterhaltung |
| Farbig hinterlegter Text | Deine Aufträge |
| Grauer Text | Einzelne Schritte, zum Beispiel „Klickt in Notizen“ |
| Orangefarbener Text | Etwas ging nicht oder ist gesperrt |
| Mikrofon | Sprechen |
| Quadrat | Anhalten, nur während einer Aufgabe |

Ein kurz aufleuchtender Kreis auf dem Bildschirm zeigt, wo MacActivi gerade etwas tut.

## 5. Aufträge schreiben

Auftrag eintippen und Return drücken.

**Gut:** App, Ziel und Ende nennen.

- „Lege in Notizen eine neue Notiz ‚Einkauf‘ mit Milch, Brot und Käse an.“
- „Such in Safari nach Zugverbindungen von Berlin nach Hamburg morgen früh und nenn mir die drei schnellsten.“
- „Stell in den Systemeinstellungen den dunklen Modus ein.“
- „Öffne in Mail die neueste Nachricht und fasse sie zusammen. Nichts beantworten.“

**Während der Arbeit nachsteuern:** Einfach weiterschreiben. MacActivi berücksichtigt den Hinweis beim nächsten Schritt.

**Nachfragen:** Der Verlauf bleibt erhalten, „und jetzt noch Butter dazu“ funktioniert. Für ein neues Thema beginnst du besser eine neue Unterhaltung, das ist schneller und günstiger.

**Lange Aufgaben:** Nach 80 Schritten hält MacActivi an. Mit „weiter“ macht es weiter.

**Wichtig:** MacActivi fragt nicht vor jeder Aktion nach. Das Modell ist angewiesen, vor dem Senden, Kaufen oder Löschen zu fragen, wenn das nicht dein Auftrag war. Eine Garantie ist das nicht. Bleib bei heiklen Aufgaben dabei.

## 6. Mit Sprache steuern

**Halten:** ⌃⌥ Leertaste gedrückt halten, bei „Ich höre zu …“ sprechen, loslassen. Der Auftrag startet sofort.

**Klicken:** Auf das Mikrofon klicken und sprechen. Nach knapp zwei Sekunden Stille geht der Auftrag los. Sagst du nichts, endet die Aufnahme nach acht Sekunden.

**Gespräch:** Den Kurzbefehl für das Gespräch einmal drücken und sprechen. MacActivi erledigt den Auftrag, antwortet und hört danach wieder zu. Noch einmal drücken schaltet es aus, was du gerade gesagt hast, wird noch ausgeführt. Die Tasten legst du unter **Einstellungen → Bedienung** fest. Ohne Kurzbefehl geht es über die Menüleiste mit „Gespräch starten“.

Das Gespräch endet auch von selbst: nach zwei Minuten Stille, bei einem Fehler oder mit zweimal Escape. Solange es zuhört, gilt alles Gesprochene als Auftrag, auch der Fernseher im Hintergrund.

**Abbrechen:** Zweimal Escape. Es wird nichts abgeschickt.

- **Sprache:** Deutsch oder Englisch, umstellbar unter „Bedienung“. Die Erkennung läuft auf deinem Mac. Fehlt das Sprachmodell, lädt macOS es beim ersten Mal.
- **Vorlesen:** Hast du gesprochen, liest MacActivi die Antwort vor. Getippte Aufträge beantwortet es stumm. Ein neuer Auftrag oder zweimal Escape beendet das Vorlesen.

### Kurzbefehle ändern

1. **Einstellungen → Bedienung** öffnen und auf das Feld klicken. Dort steht dann „Tasten drücken …“.
2. Die gewünschten Tasten zusammen drücken. Sie gelten sofort.

Escape bricht ab. Buchstaben und Ziffern brauchen zwei Zusatztasten, zum Beispiel ⌃⌥K. F-Tasten gehen auch allein.

## 7. Anhalten

Beides geht in jeder App:

| Tasten | Wirkung |
|---|---|
| **⌃⌥ Escape** (Notausstopp) | Bricht Aufgabe, wartende Schritte, Aufnahme, Gespräch und Vorlesen ab. Sperrt alle MCP-Programme |
| **Zweimal schnell Escape** | Dasselbe, sperrt MCP-Programme aber nur, wenn in den letzten zwei Minuten eines gearbeitet hat |

Gesperrte MCP-Programme warten, bis du im Fenster **Wieder erlauben** klickst. Die Notaus-Taste änderst du unter **Einstellungen → Bedienung**, ganz abschalten lässt sie sich nicht. Beim Tippen in ein Passwortfeld kann macOS das zweimalige Escape verschlucken, nimm dann die Notaus-Taste oder die Menüleiste.

Schon ausgeführte Schritte macht der Stopp nicht rückgängig. Dafür hilft in vielen Apps ⌘Z.

## 8. Modell wechseln

Im Fenster oben auf den Modellnamen klicken und ein anderes wählen. Dort steht je Anbieter das Modell, das du eingerichtet hast. „Modelle einrichten …“ öffnet die Einstellungen.

Ein Wechsel beginnt eine neue Unterhaltung. Das neue Modell kennt den bisherigen Verlauf nicht. Wurde es noch nie benutzt, testet und kalibriert MacActivi es zuerst (Abschnitt 3).

## 9. Was MacActivi in Apps kann

Das Modell wählt diese Funktionen selbst aus. Über MCP stehen sie anderen Programmen unter den Namen in Klammern zur Verfügung.

### Apps auflisten (`list_apps`)
Zeigt laufende und installierte Apps. *„Welche Apps laufen gerade?“*

### App lesen (`read_app`)
Öffnet die App bei Bedarf und liest das aktuelle Fenster: alle Knöpfe, Felder und Texte als nummerierte Liste, dazu ein Bild. *„Was steht in der offenen Notiz?“*

### Klicken (`click`)
Klickt Knöpfe, Links und Felder, auch doppelt oder mit rechts. Menüs werden ausgelesen, ohne sichtbar aufzuklappen. *„Klick in Mail auf Archivieren.“*

### Schreiben (`type_text`)
Fügt Text an der Schreibmarke ein. Ein Zeilenumbruch drückt Return, in Chats schickt das die Nachricht ab. *„Schreib darunter: Bis morgen.“*

### Werte setzen (`set_value`)
Ersetzt den ganzen Inhalt eines Feldes oder stellt einen Regler ein. *„Setz den Betreff auf ‚Angebot März‘.“*

### Text markieren (`select_text`)
Markiert eine bestimmte Stelle. *„Mach das Wort ‚wichtig‘ fett.“*

### Tasten drücken (`press_key`)
Einzelne Tasten und Kurzbefehle, passend zu deiner Tastaturbelegung. *„Sichere das Dokument mit ⌘S.“*

### Scrollen (`scroll`)
Blättert im Fenster oder in einem Bereich. *„Lies den Artikel bis zum Ende.“*

### Ziehen (`drag`)
Verschiebt Dinge oder zieht einen Bereich auf. *„Zieh den Regler ganz nach rechts.“*

### Zusatzaktionen (`run_action`)
Löst Besonderes aus, das ein Element anbietet, zum Beispiel sein Kontextmenü.

### Warten (`wait`)
Wartet bis zu 30 Sekunden, etwa bis eine Seite geladen ist.

**Vorder- oder Hintergrund?** Klicks auf Elemente, Texteingabe und Menüs gehen meist im Hintergrund, du kannst weiterarbeiten. Bei Kurzbefehlen, Klicks nach Bildposition, Ziehen und manchem Scrollen holt MacActivi die App nach vorn und bewegt kurz den Mauszeiger.

## 10. Gesperrte Ziele

| Ziel | Gesperrt |
|---|---|
| Passwort-Manager (Passwörter, Schlüsselbundverwaltung, 1Password, Bitwarden, Dashlane, LastPass, NordPass, Proton Pass, KeePassXC, Enpass, Strongbox) | immer |
| Passwortfelder in allen Apps | immer |
| Sicherheits- und Anmeldedialoge von macOS | immer |
| MacActivi selbst | immer |
| Terminal-Apps (Terminal, iTerm2, Warp, kitty, WezTerm, Ghostty, Alacritty, Hyper, Rio, Wave, Tabby) | bis du sie freigibst |

Terminals gibst du unter **Einstellungen → Bedienung → Terminal-Apps steuern** frei. Bedenke: Wer ein Terminal bedient, kann auf dem Mac fast alles.

Nicht erfasst sind Terminals, die in anderen Apps stecken, etwa in VS Code oder Cursor.

## 11. MCP: andere Programme steuern den Mac

Über MCP können Claude, ChatGPT-Desktop, Codex, Hermes, OpenCode und andere die Funktionen aus Abschnitt 9 benutzen. Dann denkt das Modell des anderen Programms, MacActivi führt nur aus. Ein Modell in MacActivi brauchst du dafür nicht.

1. **Einstellungen → MCP** einschalten. Ab Werk ist es aus.
2. Das Programm verbinden, siehe [Verbinden](VERBINDEN.md).
3. Im Fenster siehst du mit „MCP: …“, was gerade passiert.

Solange der Schalter an ist, kann jedes Programm deines Benutzerkontos den Mac über MacActivi bedienen. Gesperrte Ziele bleiben gesperrt, und der Notausstopp gilt auch hier.

MacActivi muss nicht laufen, das andere Programm startet es bei Bedarf.

## 12. Alle Einstellungen

| Bereich | Einstellung | Bedeutung | Ab Werk |
|---|---|---|---|
| Modell | Anbieter | Wer das Modell bereitstellt | Lokal |
| | API-Key | Zugang zum Anbieter | leer |
| | Server | Adresse des lokalen Servers | Ollama |
| | Modell | Name des Modells, auch frei eintippbar | leer |
| | Modell kann Screenshots lesen | Schickt Bilder mit | an |
| | Neu kalibrieren | Testet das Modell noch einmal | – |
| Bedienung | Kurzbefehl „Fenster“ | Kurz drücken öffnet das Fenster, halten nimmt Sprache auf | ⌃⌥ Leertaste |
| | Kurzbefehl „Gespräch“ | Schaltet das Sprachgespräch ein und aus | leer |
| | Kurzbefehl „Notausstopp“ | Bricht sofort alles ab und sperrt MCP | ⌃⌥ Escape |
| | Gesprochene Sprache | Deutsch oder Englisch | Deutsch |
| | Antwort vorlesen, wenn ich gesprochen habe | Sprachausgabe | an |
| | Terminal-Apps steuern | Hebt die Sperre für Terminals auf | aus |
| MCP | Anderen Programmen erlauben … | Schaltet den MCP-Zugriff frei | aus |
| | Konfiguration kopieren | Text zum Einfügen in andere Programme | – |
| Freigaben | Drei Zeilen | Stand der macOS-Freigaben | – |

## 13. Datenschutz

**An das Modell gehen** dein Auftrag, der Text der Oberfläche und die Screenshots der Fenster, die MacActivi bedient. Dazu gehört alles, was dort sichtbar ist, zum Beispiel der Inhalt einer offenen Mail. Bei `list_apps` gehen auch die Namen deiner Apps mit.

| Modell | Wohin |
|---|---|
| Anthropic, OpenAI, Gemini, OpenRouter | an diesen Anbieter, bei OpenRouter auch an den Betreiber des Modells |
| Ollama-Modell mit „cloud“ im Namen | an Ollama |
| Andere lokale Modelle | bleibt auf deinem Mac |
| MCP | an das Programm, das MacActivi benutzt, und dessen Anbieter |

**Auf dem Mac bleibt** deine Stimme. Die Erkennung und das Vorlesen laufen lokal.

**Gespeichert werden** Einstellungen und Testergebnisse der Modelle (`io.activi.macactivi`) sowie API-Keys (Schlüsselbund, `io.activi.macactivi.keys`). Verlauf und Screenshots hält MacActivi nur im Arbeitsspeicher, nach dem Beenden sind sie weg.

## 14. Grenzen

- MacActivi arbeitet Schritt für Schritt. Ein Auftrag dauert deshalb meist länger, als wenn du selbst klickst.
- Apps ohne ordentliche Bedienungshilfen, etwa Spiele, gehen nur über Bilder und damit ungenauer.
- Gelesen wird das aktuelle Fenster, nicht alle Fenster einer App.
- Systemweite Kurzbefehle wie ⌘Leertaste oder ⌘Tab gehen nicht, weil Tasten nur an die jeweilige App geschickt werden.
- Bei gesperrtem Bildschirm arbeitet MacActivi nicht.
- Webseiten und Mails können versuchen, das Modell mit verstecktem Text umzulenken. Es ist angewiesen, das zu ignorieren, sicher ist das nie.

**Geprüft am 25.12.2026:** Textaufträge mit einem lokalen Modell und MCP. Mit `scripts/selftest.sh` außerdem alle Funktionen, Passwortfelder, Sperrliste und Notausstopp an einer Test-App. In Chrome Lesen, Klicken und Ausfüllen einer Testseite. Kalibrierung mit `gemma4:31b-cloud` (Raster 0 bis 1000, 6 von 6), `minimax-m3:cloud` (Pixel, meist 5 von 6) und `kimi-k2.6:cloud` (schwankt). **Noch nicht praktisch geprüft:** Mikrofon, Gespräch, Vorlesen, Anthropic, OpenAI, Gemini und OpenRouter mit echtem Key, Electron-Apps.

## 15. Fehlerbehebung

| Problem | Lösung |
|---|---|
| Der Kurzbefehl tut nichts oder öffnet eine andere App | Unter „Bedienung“ andere Tasten festlegen. macOS meldet nicht immer, wenn eine andere App dieselben benutzt |
| Beim Festlegen kommen keine Tasten an | Eine andere App fängt sie ab, andere Tasten nehmen |
| Auftrag startet nicht, Freigaben öffnen sich | Bedienungshilfen erlauben |
| Freigabe ist gesetzt, wird aber nicht erkannt | In den Systemeinstellungen MacActivi aus der Liste entfernen, neu hinzufügen, App neu starten |
| Freigaben gelten nur manchmal, oder MacActivi läuft doppelt | Die App selbst öffnen, zum Beispiel mit Spotlight. Startet ein Skript im Terminal die Programmdatei, prüft macOS die Freigaben des Terminals |
| „Ohne die Freigabe ‚Bildschirmaufnahme‘ …“ | Freigabe erteilen, MacActivi neu starten |
| macOS fragt erneut, ob MacActivi direkt auf den Bildschirm zugreifen darf | Normal, kommt etwa alle 30 Tage. Erlauben. Solange die Frage offen ist, kommt keine App nach vorn |
| „Zugriff verweigert. API-Key prüfen.“ | Key neu einfügen und „Laden“ klicken |
| „Limit erreicht oder Guthaben aufgebraucht.“ | Guthaben beim Anbieter prüfen oder kurz warten |
| „Modell oder Adresse nicht gefunden.“ | Modell neu aus der Liste wählen, Server-Adresse prüfen |
| „Dieses Modell gibt es beim Anbieter nicht mehr.“ | Der Anbieter hat es abgeschaltet, ein anderes wählen |
| „Der Modell-Server antwortet nicht.“ | Ollama oder LM Studio starten |
| „Die Antwort des Modells wurde abgeschnitten.“ | Auftrag in kleinere Teile zerlegen |
| Lokales Modell vergisst den Auftrag | Ollama mit `OLLAMA_CONTEXT_LENGTH=32768` starten oder ein größeres Modell nehmen |
| Modell dreht sich im Kreis | Anhalten, Auftrag genauer fassen, stärkeres Modell wählen |
| Klicks landen daneben | Fenster nicht bewegen, während MacActivi arbeitet. Sonst unter „Modell“ auf „Neu kalibrieren“ klicken |
| „… trifft darin aber nicht genau genug“ | „Neu kalibrieren“ versuchen, manche Modelle schwanken. Sonst ein anderes Modell wählen |
| MCP-Programm meldet „MCP access is turned off“ | Schalter unter „MCP“ einschalten |
| MCP-Programm meldet „The user stopped MacActivi“ | Im Fenster „Wieder erlauben“ klicken |
| MCP-Programm meldet „MacActivi.app wurde nicht gefunden“ | `scripts/build.sh --install` ausführen |

## 16. Aktualisieren und entfernen

**Aktualisieren:** Im Repo-Ordner:

```sh
git pull
scripts/dmg.sh
open dist/MacActivi.dmg
```

Dann MacActivi beenden, wie beim Installieren auf „Programme“ ziehen und **Ersetzen** wählen. Schneller und ohne Ziehen geht es mit `scripts/build.sh --install`.

Einstellungen, API-Keys und Freigaben bleiben erhalten, solange die App mit derselben Signatur gebaut wird.

**Umstieg von SkY-REA:** So hieß die App bis Version 1.0. MacActivi übernimmt beim ersten Start Einstellungen und API-Keys. Fragt macOS dabei nach dem Schlüsselbund, erlaube den Zugriff. Die Freigaben aus Abschnitt 2 musst du neu erteilen und MCP-Programme mit den neuen Namen [neu verbinden](VERBINDEN.md). Beende SkY-REA vorher, sonst reagieren beide Apps auf dieselben Tasten. Läuft MacActivi, entfernst du die Reste so:

```sh
tccutil reset All local.skyrea.app
defaults delete local.skyrea.app
rm -rf ~/Library/Application\ Support/SkyREA
```

Lösche die alte App erst danach, sonst findet `tccutil` ihre Freigaben nicht mehr.

Alte API-Keys stehen in der Schlüsselbundverwaltung unter `local.skyrea.keys`.

**Entfernen:** MacActivi beenden, dann:

```sh
tccutil reset All io.activi.macactivi
defaults delete io.activi.macactivi
rm -rf /Applications/MacActivi.app ~/Library/Application\ Support/MacActivi
```

Die API-Keys löschst du in der Schlüsselbundverwaltung: nach `io.activi.macactivi.keys` suchen und die Einträge entfernen. Plugins in anderen Programmen entfernst du wie in [Verbinden](VERBINDEN.md) beschrieben.
