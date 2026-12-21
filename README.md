# Toon Shooter

Ein kleiner Comic-Shooter für 2 bis 4 Spieler, gebaut mit [Godot 4.8](https://godotengine.org).

## Starten

1. Godot 4.8 installieren: `winget install GodotEngine.GodotEngine --version 4.8`
2. Dieses Projekt einmal in Godot öffnen, damit die 3D-Modelle eingelesen werden.
3. `Play.bat` doppelklicken, Klasse wählen und auf **Host game** klicken.

Mitspieler geben die IP-Adresse des Hosts ein und klicken auf **Join game** (UDP-Port 7777).

## Steuerung

| Taste | Zu Fuß | Im Hubschrauber |
| --- | --- | --- |
| W, A, S, D | laufen | fliegen |
| Leertaste | springen | steigen |
| Umschalt links | rennen | sinken |
| Linke Maustaste | schießen | Bordwaffe |
| Rechte Maustaste | zielen | Zoom |
| F | | Rakete |
| V | Perspektive wechseln | Cockpit |
| E | einsteigen | aussteigen |
| Esc | Pause und Einstellungen | Pause und Einstellungen |

## Ordner

- `scripts`: der Code, `scenes`: die Szenen, `models`: die Figuren, `shaders`: der Comic-Look
- `tests/run_test.ps1`: automatischer Test mit mehreren Fenstern
