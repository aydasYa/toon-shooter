extends Node
## Einstellungen des Spielers. Sie werden gespeichert und bleiben nach dem Schliessen erhalten.

const FILE := "user://settings.cfg"

var mouse_sensitivity := 1.0   # Drehen zu Fuss
var heli_sensitivity := 1.0    # Hoeher = der Hubschrauber lenkt direkter


func _ready() -> void:
	var config := ConfigFile.new()
	if config.load(FILE) != OK:
		return   # Beim ersten Start gibt es noch keine Datei.
	mouse_sensitivity = clampf(config.get_value("controls", "mouse", 1.0), 0.2, 3.0)
	heli_sensitivity = clampf(config.get_value("controls", "heli", 1.0), 0.2, 3.0)


func save() -> void:
	var config := ConfigFile.new()
	config.set_value("controls", "mouse", mouse_sensitivity)
	config.set_value("controls", "heli", heli_sensitivity)
	config.save(FILE)
