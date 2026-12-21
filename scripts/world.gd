class_name World
extends Node3D
## Die kleine Test-Karte: Boden, Mauern, Haeuser, Kisten, Baeume, Licht.

const HELICOPTER := preload("res://scenes/helicopter.tscn")
const SIZE := 160.0   # Gross genug zum Fliegen.
# Blau startet links oben, Rot rechts unten, Uebungsgegner in den anderen Ecken.
const BLUE_SPAWNS: Array[Vector3] = [Vector3(-20, 0.2, -20), Vector3(-24, 0.2, -14)]
const RED_SPAWNS: Array[Vector3] = [Vector3(20, 0.2, 20), Vector3(24, 0.2, 14)]
const DUMMY_SPAWNS: Array[Vector3] = [Vector3(-8, 0.2, -16), Vector3(0, 0.2, -20), Vector3(8, 0.2, 16)]


func _ready() -> void:
	_build_light()
	_build_ground()
	_build_cover()
	_build_outskirts()
	_build_helicopters()


## Nur Server: Godot berechnet einmal, wo man laufen kann. So finden Bots um Haeuser herum.
func bake_paths() -> void:
	var walkable := NavigationMesh.new()
	walkable.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	walkable.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	walkable.geometry_source_group_name = "walkable_world"
	add_to_group("walkable_world")
	walkable.agent_radius = 0.5
	walkable.agent_height = 2.0
	walkable.agent_max_climb = 0.25
	var region := NavigationRegion3D.new()
	region.navigation_mesh = walkable
	add_child(region)
	region.bake_navigation_mesh()   # Im Hintergrund, das Spiel laeuft weiter.


func random_spawn(team: int) -> Vector3:
	var spawns := DUMMY_SPAWNS
	if team == Classes.BLUE:
		spawns = BLUE_SPAWNS
	elif team == Classes.RED:
		spawns = RED_SPAWNS
	return spawns.pick_random() + Vector3(randf_range(-2, 2), 0.0, randf_range(-2, 2))


func _build_light() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_color = Color("fff1d6")
	sun.shadow_enabled = true
	add_child(sun)

	var sky_look := ProceduralSkyMaterial.new()
	sky_look.sky_top_color = Color("3d9be0")
	sky_look.sky_horizon_color = Color("c9ecf5")
	sky_look.ground_horizon_color = Color("c9ecf5")
	sky_look.ground_bottom_color = Color("7fb069")
	var sky := Sky.new()
	sky.sky_material = sky_look
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("a9c4e8")
	environment.ambient_light_energy = 0.55
	var holder := WorldEnvironment.new()
	holder.environment = environment
	add_child(holder)

	# Kamera fuers Menue. Spaeter uebernimmt die Kamera der eigenen Figur.
	var menu_camera := Camera3D.new()
	add_child(menu_camera)
	menu_camera.look_at_from_position(Vector3(24, 14, 30), Vector3.ZERO)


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


func _build_helicopters() -> void:
	for side: float in [-1.0, 1.0]:
		var pos := Vector3(28 * side, 0.1, 28 * side)
		Toon.solid_box(self, Vector3(9, 0.1, 9), pos - Vector3(0, 0.05, 0), Color("6b7078"), 0.0)
		var heli := HELICOPTER.instantiate() as Helicopter
		# Gleicher Name auf jedem PC, sonst findet das Netzwerk ihn nicht.
		heli.name = "Heli1" if side < 0.0 else "Heli2"
		heli.position = pos + Vector3(0, 0.1, 0)
		add_child(heli)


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
