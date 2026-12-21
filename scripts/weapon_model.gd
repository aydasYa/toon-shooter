class_name WeaponModel
extends Node3D
## Baut die Waffen aus Einzelteilen. Der Lauf zeigt immer nach -Z (in Godot "vorne").
## Dasselbe Modell wird in der Hand der Figur und in der Ich-Perspektive benutzt.

const STEEL := Color("4b525b")
const DARK := Color("23272c")
const GRIP := Color("33383e")
const WOOD := Color("9a6236")
const SAND := Color("b59a63")
const GREEN := Color("5f6b3a")
const ORANGE := Color("f2912e")

var muzzle := Vector3(0, 0, -0.7)      # Hier kommt der Schuss heraus.
var grip := Vector3(0, -0.1, 0.1)      # Rechte Hand
var fore := Vector3(0, -0.05, -0.3)    # Linke Hand
var sight := Vector3(0, 0.12, 0)       # Durch diesen Punkt schaut das Auge.
var magazine: Node3D                   # Bewegt sich beim Nachladen.
var magazine_home := Vector3.ZERO

var _line := 0.01


static func build(kind: String, outline: float) -> WeaponModel:
	var weapon := WeaponModel.new()
	weapon._line = outline
	match kind:
		"rifle":
			weapon._build_rifle()
		"sniper":
			weapon._build_sniper()
		"mg":
			weapon._build_mg()
		"knife":
			weapon._build_knife()
	return weapon


## Eine Comic-Granate, in der Hand und im Flug dieselbe.
static func grenade(radius: float) -> Node3D:
	var model := Node3D.new()
	Toon.sphere(model, radius, Vector3.ZERO, Color("5f7d34"), radius * 0.1)
	Toon.box(model, Vector3(2.08, 0.4, 0.5) * radius, Vector3.ZERO, Color("f2c230"), 0.0)
	Toon.box(model, Vector3(0.6, 0.6, 0.6) * radius, Vector3(0, radius * 1.1, 0), Color("2d3138"), radius * 0.08)
	Toon.box(model, Vector3(0.25, 0.9, 0.35) * radius, Vector3(0, radius * 0.95, radius * 0.6), Color("cfd6dc"), 0.0)
	return model


func _box(size: Vector3, pos: Vector3, color: Color, tilt := 0.0, parent: Node3D = self) -> void:
	Toon.box(parent, size, pos, color, _line).rotation.x = tilt


func _tube(radius: float, length: float, pos: Vector3, color: Color) -> void:
	Toon.tube(self, radius, length, pos, color, _line)


func _make_magazine(home: Vector3) -> void:
	magazine = Node3D.new()
	magazine.position = home
	magazine_home = home
	add_child(magazine)


## Leuchtender Punkt, den man im Visier sieht. Ein bisschen durchsichtig, damit er nichts verdeckt.
func _glow(radius: float, pos: Vector3, color: Color) -> void:
	var dot := Toon.sphere(self, radius, pos, color, 0.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color, 0.9)
	dot.material_override = mat


## Sturmgewehr mit Rotpunkt-Visier
func _build_rifle() -> void:
	_box(Vector3(0.07, 0.1, 0.36), Vector3(0, 0, 0), STEEL)
	_box(Vector3(0.074, 0.045, 0.2), Vector3(0, -0.035, 0.04), DARK)
	_box(Vector3(0.076, 0.03, 0.09), Vector3(0, 0.02, -0.04), ORANGE)
	_box(Vector3(0.04, 0.018, 0.5), Vector3(0, 0.06, -0.12), DARK)
	# Handschutz mit Lueftungsschlitzen
	_box(Vector3(0.068, 0.078, 0.28), Vector3(0, 0.0, -0.32), SAND)
	for z: float in [-0.24, -0.32, -0.4]:
		_box(Vector3(0.074, 0.022, 0.045), Vector3(0, 0.005, z), DARK)
	_tube(0.014, 0.2, Vector3(0, 0.005, -0.55), DARK)
	_tube(0.024, 0.08, Vector3(0, 0.005, -0.66), STEEL)
	# Schulterstuetze
	_tube(0.022, 0.16, Vector3(0, 0.005, 0.24), DARK)
	_box(Vector3(0.055, 0.12, 0.14), Vector3(0, -0.02, 0.35), SAND)
	_box(Vector3(0.06, 0.14, 0.025), Vector3(0, -0.025, 0.43), DARK)
	# Griff und Abzugsbuegel
	_box(Vector3(0.045, 0.14, 0.06), Vector3(0, -0.11, 0.12), GRIP, -0.3)
	_box(Vector3(0.015, 0.01, 0.09), Vector3(0, -0.09, 0.03), DARK)
	_make_magazine(Vector3(0, -0.05, -0.07))
	_box(Vector3(0.044, 0.1, 0.075), Vector3(0, -0.05, 0), GRIP, 0.1, magazine)
	_box(Vector3(0.046, 0.09, 0.075), Vector3(0, -0.13, -0.015), GRIP, 0.28, magazine)
	# Rotpunkt-Visier
	_box(Vector3(0.05, 0.022, 0.08), Vector3(0, 0.078, 0), DARK)
	for side: float in [-1.0, 1.0]:
		_box(Vector3(0.007, 0.062, 0.03), Vector3(0.031 * side, 0.12, -0.01), DARK)
	_box(Vector3(0.069, 0.007, 0.03), Vector3(0, 0.154, -0.01), DARK)
	_glow(0.00234, Vector3(0, 0.122, -0.01), Color("ff2a1a"))
	muzzle = Vector3(0, 0.005, -0.72)
	grip = Vector3(0, -0.11, 0.12)
	fore = Vector3(0, -0.055, -0.33)
	sight = Vector3(0, 0.122, -0.01)


## Praezisionsgewehr mit Zielfernrohr und Holzschaft
func _build_sniper() -> void:
	_box(Vector3(0.06, 0.085, 0.42), Vector3(0, 0, 0), STEEL)
	_box(Vector3(0.066, 0.06, 0.6), Vector3(0, -0.045, -0.18), WOOD)
	_tube(0.017, 0.62, Vector3(0, 0.015, -0.6), DARK)
	_tube(0.03, 0.17, Vector3(0, 0.015, -0.98), GRIP)
	# Schaft mit Wangenauflage
	_box(Vector3(0.052, 0.09, 0.2), Vector3(0, -0.045, 0.27), WOOD, 0.12)
	_box(Vector3(0.056, 0.13, 0.13), Vector3(0, -0.055, 0.4), WOOD)
	_box(Vector3(0.05, 0.03, 0.14), Vector3(0, 0.025, 0.36), GREEN)
	_box(Vector3(0.06, 0.15, 0.025), Vector3(0, -0.055, 0.475), DARK)
	_box(Vector3(0.045, 0.13, 0.06), Vector3(0, -0.12, 0.14), WOOD, -0.45)
	# Kammerstengel
	_box(Vector3(0.07, 0.014, 0.014), Vector3(0.055, 0.01, 0.1), STEEL)
	Toon.sphere(self, 0.017, Vector3(0.095, 0.01, 0.1), DARK, _line)
	# Zielfernrohr
	for z: float in [-0.07, 0.07]:
		_box(Vector3(0.03, 0.05, 0.03), Vector3(0, 0.06, z), DARK)
	_tube(0.024, 0.26, Vector3(0, 0.105, 0), DARK)
	_tube(0.036, 0.09, Vector3(0, 0.105, -0.17), DARK)
	_tube(0.031, 0.07, Vector3(0, 0.105, 0.15), DARK)
	Toon.tube(self, 0.029, 0.004, Vector3(0, 0.105, -0.217), Color("6fd0ee"), 0.0)
	_box(Vector3(0.025, 0.025, 0.025), Vector3(0, 0.137, 0), GRIP)
	# Zweibein, nach vorn geklappt
	for side: float in [-1.0, 1.0]:
		_box(Vector3(0.012, 0.012, 0.26), Vector3(0.028 * side, -0.035, -0.58), DARK)
	_make_magazine(Vector3(0, -0.07, -0.03))
	_box(Vector3(0.042, 0.1, 0.1), Vector3(0, -0.045, 0), GRIP, 0.0, magazine)
	muzzle = Vector3(0, 0.015, -1.08)
	grip = Vector3(0, -0.12, 0.14)
	fore = Vector3(0, -0.085, -0.3)
	sight = Vector3(0, 0.105, 0.1)


## Schweres Maschinengewehr mit Munitionskasten
func _build_mg() -> void:
	_box(Vector3(0.1, 0.13, 0.42), Vector3(0, 0, 0), STEEL)
	_box(Vector3(0.106, 0.04, 0.3), Vector3(0, 0.075, -0.02), DARK)
	_box(Vector3(0.108, 0.03, 0.14), Vector3(0, 0.0, 0.1), ORANGE)
	# Lauf mit Kuehlringen
	_tube(0.045, 0.36, Vector3(0, 0.01, -0.39), DARK)
	for i in 5:
		_tube(0.054, 0.022, Vector3(0, 0.01, -0.26 - i * 0.065), STEEL)
	_tube(0.02, 0.24, Vector3(0, 0.01, -0.68), DARK)
	_tube(0.034, 0.09, Vector3(0, 0.01, -0.83), STEEL)
	# Tragegriff
	_box(Vector3(0.02, 0.05, 0.02), Vector3(0.062, 0.06, -0.13), DARK)
	_box(Vector3(0.028, 0.028, 0.15), Vector3(0.075, 0.085, -0.09), GRIP)
	# Schulterstuetze und Griffe
	_box(Vector3(0.08, 0.1, 0.14), Vector3(0, -0.01, 0.28), GRIP)
	_box(Vector3(0.085, 0.16, 0.08), Vector3(0, -0.03, 0.38), GREEN)
	_box(Vector3(0.09, 0.18, 0.025), Vector3(0, -0.03, 0.43), DARK)
	_box(Vector3(0.05, 0.15, 0.065), Vector3(0, -0.13, 0.13), GRIP, -0.3)
	_box(Vector3(0.045, 0.13, 0.045), Vector3(0, -0.1, -0.33), GRIP)
	# Munitionskasten mit Gurt
	_make_magazine(Vector3(-0.02, -0.1, -0.08))
	_box(Vector3(0.15, 0.15, 0.17), Vector3(0, -0.06, 0), GREEN, 0.0, magazine)
	_box(Vector3(0.154, 0.03, 0.174), Vector3(0, 0.0, 0), DARK, 0.0, magazine)
	for i in 4:
		_box(Vector3(0.05, 0.014, 0.014), Vector3(-0.075, 0.02 + i * 0.024, 0.0), Color("e0b043"), 0.0, magazine)
	# Kimme (hinten) und Korn (vorne)
	for side: float in [-1.0, 1.0]:
		_box(Vector3(0.012, 0.04, 0.012), Vector3(0.02 * side, 0.115, 0.1), DARK)
	_box(Vector3(0.01, 0.1, 0.012), Vector3(0, 0.08, -0.56), DARK)
	_glow(0.0045, Vector3(0, 0.132, -0.555), Color("ff9d2e"))
	muzzle = Vector3(0, 0.01, -0.89)
	grip = Vector3(0, -0.13, 0.13)
	fore = Vector3(0, -0.12, -0.33)
	sight = Vector3(0, 0.132, 0.1)


## Wurfmesser: Klinge nach vorn
func _build_knife() -> void:
	_box(Vector3(0.012, 0.04, 0.16), Vector3(0, 0, -0.13), Color("cfd6dc"))
	var tip := PrismMesh.new()
	tip.size = Vector3(0.04, 0.07, 0.012)
	var point := MeshInstance3D.new()
	point.mesh = tip
	point.material_override = Toon.material(Color("cfd6dc"), false, _line)
	point.position = Vector3(0, 0, -0.245)
	# Das Prisma zeigt nach oben. So gedreht zeigt die Spitze nach vorn.
	point.basis = Basis(Vector3.UP, Vector3.FORWARD, Vector3.LEFT)
	add_child(point)
	_box(Vector3(0.03, 0.06, 0.018), Vector3(0, 0, -0.045), DARK)
	_box(Vector3(0.024, 0.034, 0.11), Vector3(0, 0, 0.02), WOOD)
	_box(Vector3(0.028, 0.04, 0.02), Vector3(0, 0, 0.08), DARK)
	muzzle = Vector3(0, 0, -0.28)
	grip = Vector3(0, 0, 0.02)
