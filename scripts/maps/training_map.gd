class_name TrainingMap
extends GameMap
## Die kleine Uebungskarte: Boden, Mauern, Haeuser, Kisten, Baeume.

const SIZE := 160.0   # Gross genug zum Fliegen.


func _init() -> void:
	size = SIZE
	# Blau startet links oben, Rot rechts unten, Bots in den anderen Ecken.
	blue_spawns = [Vector3(-20, 0.2, -20), Vector3(-24, 0.2, -14)]
	red_spawns = [Vector3(20, 0.2, 20), Vector3(24, 0.2, 14)]
	bot_spawns = [Vector3(-8, 0.2, -16), Vector3(0, 0.2, -20), Vector3(8, 0.2, 16)]
	heli_spots = [Vector3(-28, 0.2, -28), Vector3(28, 0.2, 28)]


func _ready() -> void:
	_build_ground()
	_build_cover()
	_build_outskirts()
	for spot in heli_spots:
		Toon.solid_box(self, Vector3(9, 0.1, 9), spot - Vector3(0, 0.15, 0), Color("6b7078"), 0.0)

func _build_ground() -> void:
	Toon.solid_box(self, Vector3(SIZE, 1, SIZE), Vector3(0, -0.5, 0), Color("7dbb55"), 0.0)
	Toon.box(self, Vector3(5, 0.04, SIZE), Vector3(0, 0.02, 0), Color("d9b878"), 0.0)
	var wall := Color("b98d5e")
	var edge := SIZE / 2.0
	for side: float in [-1.0, 1.0]:
		Toon.solid_box(self, Vector3(SIZE, 3, 1), Vector3(0, 1.5, edge * side), wall)
		Toon.solid_box(self, Vector3(1, 3, SIZE), Vector3(edge * side, 1.5, 0), wall)


func _build_cover() -> void:
	# Die Karte ist gespiegelt, damit beide Seiten gleich fair sind.
	for side: float in [-1.0, 1.0]:
		_house(Vector3(12 * side, 0, 5 * side), Color("e8d5b0"), Color("d9623f"))
		Toon.solid_box(self, Vector3(6, 1.2, 0.8), Vector3(-9 * side, 0.6, 6 * side), Color("c8b48a"))
		Toon.solid_box(self, Vector3(0.8, 1.2, 6), Vector3(5 * side, 0.6, -10 * side), Color("c8b48a"))
		_crate(Vector3(2.5 * side, 0, 2 * side), 1.4)
		_crate(Vector3(4.2 * side, 0, 2.3 * side), 1.0)
		_crate(Vector3(-14 * side, 0, 12 * side), 1.6)
		_crate(Vector3(18 * side, 0, -8 * side), 1.4)
		_tree(Vector3(-20 * side, 0, 4 * side))
		_tree(Vector3(-6 * side, 0, 18 * side))
		_tree(Vector3(15 * side, 0, 17 * side))


## Der Rand der Karte: Doerfer, Tuerme und Wald, damit es beim Fliegen etwas zu sehen gibt.
func _build_outskirts() -> void:
	for side: float in [-1.0, 1.0]:
		for z: float in [-45.0, -20.0, 15.0, 50.0]:
			_house(Vector3(50 * side, 0, z * side), Color("e6dcc3"), Color("4a7fa8"))
		Toon.solid_box(self, Vector3(5, 14, 5), Vector3(-40 * side, 7, 45 * side), Color("a9aeb5"))
		Toon.solid_box(self, Vector3(7, 0.6, 7), Vector3(-40 * side, 14.3, 45 * side), Color("d9623f"))
		for i in 12:
			_tree(Vector3((-70 + i * 12) * side, 0, (66 + (i % 3) * 3) * side))


func _crate(pos: Vector3, size: float) -> void:
	Toon.solid_box(self, Vector3.ONE * size, pos + Vector3.UP * size / 2.0, Color("a8733f"))


func _house(pos: Vector3, wall: Color, roof: Color) -> void:
	# Drei Waende und ein Dach: Die vierte Seite ist offen, man kann hinein.
	Toon.solid_box(self, Vector3(7, 3, 0.4), pos + Vector3(0, 1.5, 2.8), wall)
	Toon.solid_box(self, Vector3(7, 3, 0.4), pos + Vector3(0, 1.5, -2.8), wall)
	var back := signf(pos.x) * 3.3
	Toon.solid_box(self, Vector3(0.4, 3, 5.2), pos + Vector3(back, 1.5, 0), wall)
	Toon.solid_box(self, Vector3(8, 0.5, 7), pos + Vector3(0, 3.25, 0), roof)


func _tree(pos: Vector3) -> void:
	Toon.solid_box(self, Vector3(0.6, 2.4, 0.6), pos + Vector3(0, 1.2, 0), Color("80512f"))
	Toon.sphere(self, 1.5, pos + Vector3(0, 3.2, 0), Color("3f9142"), 0.05)
	Toon.sphere(self, 1.0, pos + Vector3(0.8, 4.2, 0.3), Color("56ab4b"), 0.05)
