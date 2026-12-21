extends Node
## Einstellungen des Spielers. Sie werden gespeichert und bleiben nach dem Schliessen erhalten.

const FILE := "user://settings.cfg"

var mouse_sensitivity := 1.0   # Drehen zu Fuss
var heli_sensitivity := 1.0    # Hoeher = der Hubschrauber lenkt direkter
# Lautstaerken: 0 = stumm, 1 = voll
var volume_master := 0.8
var volume_weapons := 1.0
var volume_effects := 1.0
var invert_foot := true        # Maus hoch/runter umgekehrt, zu Fuss
var invert_heli := true        # und im Hubschrauber


func _ready() -> void:
	var config := ConfigFile.new()
	if config.load(FILE) != OK:
		return   # Beim ersten Start gibt es noch keine Datei.
	mouse_sensitivity = clampf(config.get_value("controls", "mouse", 1.0), 0.2, 3.0)
	heli_sensitivity = clampf(config.get_value("controls", "heli", 1.0), 0.2, 3.0)
	volume_master = clampf(config.get_value("sound", "master", 0.8), 0.0, 1.0)
	volume_weapons = clampf(config.get_value("sound", "weapons", 1.0), 0.0, 1.0)
	volume_effects = clampf(config.get_value("sound", "effects", 1.0), 0.0, 1.0)
	invert_foot = config.get_value("controls", "invert_foot", true)
	invert_heli = config.get_value("controls", "invert_heli", true)


func save() -> void:
	if Net.test_mode:
		return   # Der automatische Test darf deine Einstellungen nicht ueberschreiben.
	var config := ConfigFile.new()
	config.set_value("controls", "mouse", mouse_sensitivity)
	config.set_value("controls", "heli", heli_sensitivity)
	config.set_value("sound", "master", volume_master)
	config.set_value("sound", "weapons", volume_weapons)
	config.set_value("sound", "effects", volume_effects)
	config.set_value("controls", "invert_foot", invert_foot)
	config.set_value("controls", "invert_heli", invert_heli)
	config.save(FILE)
