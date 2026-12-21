# Toon Shooter

Ein kleiner Comic-Shooter für 2 bis 4 Spieler, gebaut mit [Godot 4.8](https://godotengine.org).

## Starten

1. Godot 4.8 installieren: `winget install GodotEngine.GodotEngine --version 4.8`
2. Dieses Projekt einmal in Godot öffnen, damit die 3D-Modelle eingelesen werden.
3. `Play.bat` doppelklicken, Klasse wählen und auf **Host game** klicken.

Mitspieler geben die IP-Adresse des Hosts ein und klicken auf **Join game** (UDP-Port 7777).

## Fertige .exe bauen

`godot --headless --export-release Windows build/ToonShooter/ToonShooter.exe` baut das Spiel für Freunde ohne Godot. Dafür braucht Godot die Export Templates 4.8. Der Ordner `build` kommt nicht auf GitHub.

## Steuerung

| Taste | Zu Fuß | Im Hubschrauber |
| --- | --- | --- |
| W, A, S, D | laufen | fliegen |
| Leertaste | springen (kostet Ausdauer) | steigen |
| Umschalt links | sprinten (kostet Ausdauer) | sinken |
| Linke Maustaste | schießen oder Messer werfen | gewählte Waffe |
| Rechte Maustaste | zielen (von außen: Zoom, Ich-Perspektive: durchs Visier) | Zoom |
| R | nachladen (18 Schuss) | |
| Q (oder 1 und 2) | Waffe / Wurfmesser | Minigun / Raketen |
| G | drei Granaten auf einmal werfen | |
| V | Perspektive wechseln | Cockpit |
| E | einsteigen | aussteigen |
| Strg | | bremsen |
| Pfeil links/rechts | | drehen (geht auch mit der Maus) |
| F3 | | Flugwerte anzeigen |
| Esc | Pause und Einstellungen | Pause und Einstellungen |

Lautstärke, Empfindlichkeit und die umgekehrte Maus stellst du unter **Settings** ein (Hauptmenü oder Esc).

## Karten

Der Host wählt die Karte im Hauptmenü. **Village** ist ein italienisches Bergdorf mit römischen Ruinen. Hinter den Bergen links und rechts ist ein Hubschrauber außer Schussweite, dort gibt es je einen zweiten Landeplatz. **Training ground** ist die kleine übungskarte. Neue Karten kommen in den Ordner `scripts/maps`.

## Zielen im Hubschrauber

Der Punkt in der Mitte zeigt, wohin du zielst. Der Ring zeigt, wohin die Waffe gerade wirklich zeigt, und zieht träge nach. Liegen beide übereinander, werden sie grün und die Schüsse landen dort. Die Minigun streut innerhalb des Rings.

## Granaten

Alle drei Klassen werfen mit G drei Granaten auf einmal. Je weiter der Wurf, desto weiter liegen sie auseinander. Eine Granate nimmt 2/6 vom vollen Leben. Schaden, Streuung und Tempo aller Waffen stehen in `scripts/weapons.gd`.

## Bots

Drei Bots (Soldier 1, Sniper 1, Gunner 1) suchen und beschießen dich. Sie sehen nicht durch Wände, brauchen einen Moment zum Reagieren und mÜssen nachladen. Ihre Genauigkeit steht oben in `scripts/bot_brain.gd`: `ACCURACY` von 0 bis 10, eingestellt ist 6.6. Hubschrauber greifen sie erstmal nicht an (`ATTACK_HELICOPTERS`).

## Fluggefühl ändern

`scenes/helicopter.tscn` in Godot öffnen, links den Knoten **Flight** anklicken und rechts im Inspector die Werte ändern. Die Comic-Neigung steht im Knoten **Visual**, die Kamera im Knoten **Camera**.

## Ordner

- `scripts`: der Code, `scenes`: die Szenen, `models`: die Figuren, `shaders`: der Comic-Look
- `tests/run_test.ps1`: automatischer Test mit mehreren Fenstern
