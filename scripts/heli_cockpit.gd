class_name HeliCockpit
extends Node3D
## Das Cockpit von innen. Nur der Pilot sieht es, und nur in der Cockpit-Ansicht.

## Hier sitzt der Kopf des Piloten.
const EYE := Vector3(0.0, 1.65, -1.0)

var _flight_screen: Label3D
var _weapon_screen: Label3D

@onready var heli: Helicopter = get_parent()


func _ready() -> void:
	var frame := Color("3b4147")
	var paint := Color("566b3a")
	# Armaturenbrett und Seitenwaende
	_part(Vector3(1.7, 0.5, 0.4), Vector3(0, 0.68, -1.95), Color("23272c"))
	_part(Vector3(1.75, 0.05, 0.5), Vector3(0, 0.95, -1.97), frame)
	for side: float in [-1.0, 1.0]:
		_part(Vector3(0.08, 0.7, 2.2), Vector3(0.86 * side, 0.75, -0.9), paint)
		_part(Vector3(0.12, 0.06, 2.2), Vector3(0.86 * side, 1.12, -0.9), frame)
		# Schraege Streben links und rechts der Scheibe
		var strut := _part(Vector3(0.07, 1.5, 0.07), Vector3(0.74 * side, 1.6, -1.95), frame)
		strut.rotation = Vector3(0.3, 0.0, 0.12 * side)
		_part(Vector3(0.07, 1.3, 0.09), Vector3(0.86 * side, 1.7, -0.75), frame)
		_part(Vector3(0.07, 0.07, 1.4), Vector3(0.68 * side, 2.3, -1.1), frame)
	_part(Vector3(1.4, 0.09, 0.09), Vector3(0, 2.3, -1.75), frame)
	# Steuerknueppel
	_part(Vector3(0.05, 0.4, 0.05), Vector3(0, 0.85, -1.5), Color("15171a"))
	_part(Vector3(0.08, 0.14, 0.08), Vector3(0, 1.08, -1.5), Color("d9472f"))

	_flight_screen = _screen(-0.46)
	_weapon_screen = _screen(0.46)


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var weapons := heli.weapons
	var speed := Vector2(heli.velocity.x, heli.velocity.z).length() * 3.6
	_flight_screen.text = "ALT  %3d m\nSPD  %3d km/h\nHULL %3d %%" % [
		roundi(heli.global_position.y), roundi(speed),
		roundi(100.0 * heli.hp / Helicopter.MAX_HP)]
	_weapon_screen.text = "%s\nHEAT %3d %%\nRKT  %d / %d" % [
		"ROCKETS" if weapons.rockets_selected else ("HOT!" if weapons.overheated else "MINIGUN"),
		roundi(weapons.heat * 100.0), weapons.rockets, HeliWeapons.MAX_ROCKETS]
	_weapon_screen.modulate = Color("ff5a3c") if weapons.overheated else Color("7dff9a")


func _part(size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	return Toon.box(self, size, pos, color, 0.006)


## Kleiner Bildschirm auf dem Armaturenbrett, zum Piloten geneigt.
func _screen(x: float) -> Label3D:
	var holder := Node3D.new()
	holder.position = Vector3(x, 1.12, -1.85)
	holder.rotation = Vector3(-0.45, -x * 0.7, 0.0)
	add_child(holder)
	Toon.box(holder, Vector3(0.46, 0.27, 0.04), Vector3.ZERO, Color("101418"), 0.008)
	var label := Label3D.new()
	# Linksbuendiger Text beginnt an dieser Stelle, also am linken Rand des Bildschirms.
	label.position = Vector3(-0.2, 0.0, 0.03)
	label.font_size = 48
	label.pixel_size = 0.0011
	label.outline_size = 0
	label.modulate = Color("7dff9a")
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	holder.add_child(label)
	return label
