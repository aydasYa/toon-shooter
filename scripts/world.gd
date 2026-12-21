class_name World
extends Node3D
## Die Spielwelt: Licht, Hubschrauber und die gewaehlte Karte (siehe Ordner maps).

const HELICOPTER := preload("res://scenes/helicopter.tscn")
const VILLAGE := 0
const TRAINING := 1
const MAP_NAMES: Array[String] = ["Village", "Training ground"]

var map: GameMap
var map_id := -1

var _menu_camera: Camera3D
var _helis: Array[Helicopter] = []


func _ready() -> void:
	_build_light()
	load_map(Net.map_id)


## Baut die gewaehlte Karte. Die Hubschrauber bleiben immer dieselben und ziehen nur um,
## sonst wuerde das Netzwerk sie nicht mehr finden.
func load_map(id: int) -> void:
	id = clampi(id, 0, MAP_NAMES.size() - 1)
	if id == map_id:
		return
	map_id = id
	if map:
		remove_child(map)
		map.queue_free()
	map = VillageMap.new() if id == VILLAGE else TrainingMap.new()
	map.name = "Map%d" % id
	add_child(map)
	_menu_camera.look_at_from_position(map.camera_from, map.camera_to)
	if _helis.is_empty():
		_build_helicopters()
	for i in _helis.size():
		_helis[i].move_home(map.heli_spots[i])


## Nur Server: Godot berechnet einmal, wo man laufen kann. So finden Bots um Haeuser herum.
func bake_paths() -> void:
	var walkable := NavigationMesh.new()
	walkable.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	walkable.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	walkable.geometry_source_group_name = "walkable_world"
	walkable.filter_baking_aabb = map.walk_area
	map.add_to_group("walkable_world")
	walkable.agent_radius = 0.5
	walkable.agent_height = 2.0
	walkable.agent_max_climb = 0.25
	var region := NavigationRegion3D.new()
	region.navigation_mesh = walkable
	map.add_child(region)
	region.bake_navigation_mesh()   # Im Hintergrund, das Spiel laeuft weiter.


func random_spawn(team: int) -> Vector3:
	var spawns := map.bot_spawns
	if team == Classes.BLUE:
		spawns = map.blue_spawns
	elif team == Classes.RED:
		spawns = map.red_spawns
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
	_menu_camera = Camera3D.new()
	add_child(_menu_camera)


func _build_helicopters() -> void:
	for i in 2:
		var heli := HELICOPTER.instantiate() as Helicopter
		# Gleicher Name auf jedem PC, sonst findet das Netzwerk ihn nicht.
		heli.name = "Heli%d" % (i + 1)
		add_child(heli)
		_helis.append(heli)
