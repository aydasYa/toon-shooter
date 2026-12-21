class_name VillageMap
extends GameMap
## "Village": ein italienisches Bergdorf mit roemischen Ruinen.
## In der Mitte die Piazza mit Kirche, Glockenturm und Rundtempel. Links startet Blau,
## rechts Rot. Dahinter liegt je ein Bergruecken mit einem Tal: Dort ist ein Hubschrauber
## ausser Schussweite. Im Norden steht ein Aquaedukt, im Sueden ein Amphitheater.
##
## Links und rechts sind gespiegelt, damit es fair ist. Zufall hat einen festen
## Startwert (seed), sonst saehe die Karte auf jedem PC anders aus.

const CELL := 2.5              # Kantenlaenge der Landschafts-Dreiecke
const RIDGE_X := 92.0          # Hier verlaufen die beiden Bergruecken.
const RIDGE_HEIGHT := 30.0
const PEAKS: Array[Vector2] = [Vector2(-38, -108), Vector2(38, -108), Vector2(-38, 108), Vector2(38, 108)]
const FLOOR := 3.1             # Hoehe eines Stockwerks

const WALLS: Array[Color] = [Color("e9b768"), Color("dd8f66"), Color("f1ddb0"), Color("e6a585"),
		Color("d9785a"), Color("f0cf8e")]
const SHUTTERS: Array[Color] = [Color("3f7d5a"), Color("3d6f94"), Color("8a4a32"), Color("5d7f3a")]
const TILES: Array[Color] = [Color("c65a35"), Color("b94f30"), Color("d16b41")]
const STONE := Color("d8cbb0")
const MARBLE := Color("efe6d2")
const OLD_STONE := Color("c9b48c")
const WOOD := Color("7a4a2a")
const GLASS := Color("33475a")
const DARK := Color("2f2a2c")

var triangles := 0
var houses := 0

var _b := MapBuilder.new()
var _random := RandomNumberGenerator.new()
var _noise := FastNoiseLite.new()


func _init() -> void:
	size = 320.0
	blue_spawns = [Vector3(-62, 0.2, -4), Vector3(-62, 0.2, 5)]
	red_spawns = [Vector3(62, 0.2, 4), Vector3(62, 0.2, -5)]
	bot_spawns = [Vector3(-10, 0.2, -12), Vector3(10, 0.2, 12), Vector3(0, 0.2, 10)]
	heli_spots = [Vector3(-60, 0.2, -22), Vector3(60, 0.2, 22)]
	bot_area = Vector2(50, 46)
	walk_area = AABB(Vector3(-72, -1, -90), Vector3(144, 6, 180))
	camera_from = Vector3(33, 19, 44)
	camera_to = Vector3(-2, 5, -8)
	_random.seed = 1207
	_noise.seed = 77
	_noise.frequency = 0.022


func _ready() -> void:
	_build_land()
	_build_houses()
	_build_piazza()
	_build_church(Vector3(0, 0, -28))
	_build_temple(Vector3(0, 0, 32))
	_build_arena(Vector3(0, 0, 66))
	_build_aqueduct(-58.0)
	for side: float in [-1.0, 1.0]:
		_build_camp(side)
		_build_fields(side)
	_build_trees()
	_b.at = Transform3D.IDENTITY
	triangles = _b.triangle_count()
	_b.finish(self)


# --- Landschaft ---

## Wie hoch ist der Boden an dieser Stelle? Im Dorf ist er ganz flach.
func height_at(x: float, z: float) -> float:
	var ax := absf(x)
	var az := absf(z)
	var bumps := _noise.get_noise_2d(x, z)   # -1 bis 1

	# Bergruecken mit einem Pass in der Mitte, durch den die Strasse fuehrt
	var ridge := smoothstep(0.0, 1.0, 1.0 - absf(ax - RIDGE_X) / 24.0)
	ridge *= 1.0 - smoothstep(60.0, 84.0, az)
	ridge *= smoothstep(6.0, 22.0, az)
	var height := ridge * RIDGE_HEIGHT * (1.0 + 0.3 * bumps)

	for peak in PEAKS:
		var near := 1.0 - Vector2(x, z).distance_to(peak) / 26.0
		height = maxf(height, smoothstep(0.0, 1.0, near) * 30.0 * (1.0 + 0.25 * bumps))

	# Sanfte Huegel ausserhalb des Dorfs, aber nicht auf der Strasse ins Tal
	var outside := smoothstep(0.0, 14.0, maxf(ax - 68.0, az - 86.0))
	if ax > 68.0:
		outside *= smoothstep(8.0, 16.0, az)
	height += outside * 1.6 * (1.0 + bumps)

	# Hohe Berge am Rand
	var edge := maxf(ax, az) + bumps * 5.0
	return height + smoothstep(134.0, 158.0, edge) * (44.0 + 8.0 * bumps)


func _build_land() -> void:
	var count := int(size / CELL)
	var half := size / 2.0
	var grid: Array[PackedVector3Array] = []
	for row in count + 1:
		var line := PackedVector3Array()
		for step in count + 1:
			var x := step * CELL - half
			var z := row * CELL - half
			line.append(Vector3(x, height_at(x, z), z))
		grid.append(line)

	var solid := PackedVector3Array()
	for row in count:
		for step in count:
			var a := grid[row][step]
			var b := grid[row][step + 1]
			var c := grid[row + 1][step + 1]
			var d := grid[row + 1][step]
			for corners: Array in [[a, b, c], [a, c, d]]:
				_b.triangle(corners[0], corners[1], corners[2], _land_color(corners, step + row))
				solid.append_array(corners)
	var ground := ConcavePolygonShape3D.new()
	ground.set_faces(solid)
	_b.shape_only(ground)

	# Unsichtbare Waende am Kartenrand
	for side: float in [-1.0, 1.0]:
		for along_x: bool in [true, false]:
			var wall := BoxShape3D.new()
			wall.size = Vector3(size, 140, 2) if along_x else Vector3(2, 140, size)
			_b.shape_only(wall, Vector3(0, 50, half * side) if along_x else Vector3(half * side, 50, 0))


func _land_color(corners: Array, checker: int) -> Color:
	var middle: Vector3 = (corners[0] + corners[1] + corners[2]) / 3.0
	var steep: float = 1.0 - absf((corners[2] - corners[0]).cross(corners[1] - corners[0]).normalized().y)
	var shade := _random.randf_range(-0.02, 0.02)
	var ax := absf(middle.x)
	var az := absf(middle.z)
	var color := Color("86b84f") if _noise.get_noise_2d(middle.x * 2.0, middle.z * 2.0) > 0.0 else Color("93c25a")
	if steep > 0.22 or middle.y > 26.0:
		color = Color("a8957a") if steep < 0.45 else Color("94826b")
	elif ax < 15.0 and az < 15.0:
		color = Color("dccba6") if checker % 2 == 0 else Color("cdb88f")   # Platten auf der Piazza
	elif az < 5.0 and ax < 130.0:
		color = Color("d8bd8a")   # Hauptstrasse, sie fuehrt durch den Pass
	elif ax < 50.0 and az < 47.5:
		color = Color("cbb48a")   # Gassen
	elif ax < 5.0 and az < 85.0:
		color = Color("d8bd8a")
	return Color(color.r + shade, color.g + shade, color.b + shade)


# --- Haeuser ---

func _build_houses() -> void:
	# Mitte (x, z), Groesse (Breite, Tiefe), Stockwerke, Blickrichtung in Grad, begehbar?
	# 0 Grad = die Haustuer zeigt nach +z (Sueden), -90 = nach -x (Westen).
	var plan := [
		# Rund um die Piazza
		[21, -10, 9, 9, 3, -90, true], [21, 10, 9, 9, 3, -90, true],
		# An der Hauptstrasse
		[33, -10.5, 10, 9, 2, 0, false], [33, 10.5, 10, 9, 3, 180, false],
		[44.5, -10, 8, 8, 2, 0, true], [44.5, 10, 8, 8, 2, 180, true],
		# Zweite Reihe
		[20.5, -25, 9, 10, 2, -90, false], [20.5, 25, 9, 10, 2, -90, true],
		[32.5, -25, 10, 9, 3, 180, true], [32.5, 25, 10, 9, 2, 0, false],
		[44.5, -25, 8, 10, 2, -90, false], [44.5, 25, 8, 10, 3, 90, false],
		# Dritte Reihe
		[18.5, -40, 8, 8, 3, 180, false], [18.5, 41, 8, 8, 2, 180, false],
		[30, -40.5, 9, 8, 2, 180, true], [30, 41, 9, 8, 2, 180, true],
		[42, -40, 9, 9, 2, 180, false], [42, 41, 9, 9, 3, 180, false],
	]
	for side: float in [1.0, -1.0]:
		for entry: Array in plan:
			var yaw: float = entry[5]
			if side < 0.0:
				yaw = -yaw   # Spiegeln
			_house(Vector3(entry[0] * side, 0, entry[1]), yaw, Vector2(entry[2], entry[3]), entry[4], entry[6])


func _house(pos: Vector3, yaw: float, footprint: Vector2, floors: int, open: bool) -> void:
	houses += 1
	var place := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), pos)
	_b.at = place
	var w := footprint.x
	var d := footprint.y
	var height := floors * FLOOR + 0.3
	var wall: Color = WALLS[_random.randi() % WALLS.size()]
	var shutter: Color = SHUTTERS[_random.randi() % SHUTTERS.size()]
	var tiles: Color = TILES[_random.randi() % TILES.size()]
	# Die vier Seiten, jeweils mit Blick nach aussen: vorn, hinten, rechts, links
	var sides: Array[Transform3D] = [
		place * Transform3D(Basis.IDENTITY, Vector3(0, 0, d / 2.0)),
		place * Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -d / 2.0)),
		place * Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(w / 2.0, 0, 0)),
		place * Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(-w / 2.0, 0, 0)),
	]
	var widths := [w, w, d, d]

	if open:
		# Unten hohl: zwei Tueren und offene Fenster, durch die man schiessen kann.
		_wall(sides[0], w, FLOOR, [Vector4(-w * 0.33, 1.3, 1.0, 2.3), Vector4(0, 2.0, 0, 2.5),
				Vector4(w * 0.33, 1.3, 1.0, 2.3)], wall)
		_wall(sides[1], w, FLOOR, [Vector4(-w * 0.25, 1.4, 1.0, 2.3), Vector4(w * 0.2, 2.0, 0, 2.5)], wall)
		for i: int in [2, 3]:
			_wall(sides[i], d - 0.6, FLOOR, [Vector4(0, 1.5, 1.0, 2.3)], wall)
		_b.at = place
		_b.box(Vector3(w, height - FLOOR, d), Vector3(0, (height + FLOOR) / 2.0, 0), wall)
		_b.box(Vector3(1.2, 0.9, 0.8), Vector3(-w * 0.3, 0.45, -d * 0.2), WOOD)
	else:
		_b.box(Vector3(w, height, d), Vector3(0, height / 2.0, 0), wall)
		_b.box(Vector3(w + 0.16, 0.6, d + 0.16), Vector3(0, 0.3, 0), STONE, 0.02)
		_b.box(Vector3(1.7, 2.6, 0.16), Vector3(0, 1.3, d / 2.0 + 0.05), STONE, 0.02, false)
		_b.box(Vector3(1.25, 2.3, 0.1), Vector3(0, 1.15, d / 2.0 + 0.12), shutter, 0.02, false)

	for i in 4:
		_b.at = sides[i]
		var columns := maxi(1, int(widths[i] / 2.9))
		for floor_number in floors:
			for column in columns:
				var x: float = (column - (columns - 1) / 2.0) * widths[i] / columns
				if floor_number == 0 and (open or (i == 0 and absf(x) < 1.6)):
					continue
				_window(x, floor_number * FLOOR + 1.75, shutter)
	_b.at = place
	if floors > 1 and _random.randf() < 0.55:
		_balcony(d / 2.0, w * 0.45)

	_b.box(Vector3(w + 0.5, 0.25, d + 0.5), Vector3(0, height + 0.12, 0), MARBLE, 0.03)
	var hip := 0.0 if _random.randf() < 0.6 else w * 0.3
	_b.roof(Vector3(w + 1.0, d * 0.26, d + 1.2), Vector3(0, height + 0.25, 0), tiles, hip)
	_b.box(Vector3(0.7, 1.6, 0.7), Vector3(w * 0.27, height + d * 0.2 + 0.4, -d * 0.18), wall, 0.03)


## Wand mit Oeffnungen. Jede Oeffnung: Mitte, Breite, Unterkante, Oberkante.
## Die Oeffnungen muessen von links nach rechts sortiert sein.
func _wall(place: Transform3D, length: float, height: float, openings: Array, color: Color) -> void:
	_b.at = place
	var z := -0.15
	var x := -length / 2.0
	for hole: Vector4 in openings:
		var left := hole.x - hole.y / 2.0
		_b.box(Vector3(left - x, height, 0.3), Vector3((x + left) / 2.0, height / 2.0, z), color, 0.0)
		if hole.z > 0.0:
			_b.box(Vector3(hole.y, hole.z, 0.3), Vector3(hole.x, hole.z / 2.0, z), color, 0.0)
			_b.box(Vector3(hole.y + 0.2, 0.12, 0.45), Vector3(hole.x, hole.z, z), STONE, 0.02)
		_b.box(Vector3(hole.y, height - hole.w, 0.3), Vector3(hole.x, (height + hole.w) / 2.0, z), color, 0.0)
		if hole.z == 0.0:   # Tuerrahmen aus Stein
			_b.box(Vector3(hole.y + 0.5, 0.25, 0.42), Vector3(hole.x, hole.w + 0.12, z), STONE, 0.02)
			for side: float in [-1.0, 1.0]:
				_b.box(Vector3(0.22, hole.w, 0.42), Vector3(hole.x + side * (hole.y / 2.0 + 0.1), hole.w / 2.0, z), STONE, 0.02)
		x = hole.x + hole.y / 2.0
	_b.box(Vector3(length / 2.0 - x, height, 0.3), Vector3((x + length / 2.0) / 2.0, height / 2.0, z), color, 0.0)


func _window(x: float, y: float, shutter: Color) -> void:
	_b.box(Vector3(1.0, 1.45, 0.1), Vector3(x, y, 0.02), STONE, 0.0, false)
	_b.box(Vector3(0.78, 1.22, 0.1), Vector3(x, y, 0.05), GLASS, 0.0, false)
	_b.box(Vector3(1.2, 0.1, 0.25), Vector3(x, y - 0.75, 0.08), STONE, 0.0, false)
	for side: float in [-1.0, 1.0]:
		_b.box(Vector3(0.42, 1.35, 0.08), Vector3(x + 0.73 * side, y, 0.05), shutter, 0.02, false)


func _balcony(front: float, width: float) -> void:
	var y := FLOOR + 0.25
	_b.box(Vector3(width, 0.18, 1.1), Vector3(0, y, front + 0.55), STONE, 0.03)
	_b.box(Vector3(width, 0.08, 0.08), Vector3(0, y + 0.95, front + 1.05), DARK, 0.0, false)
	var posts := int(width / 0.45)
	for i in posts + 1:
		_b.box(Vector3(0.05, 0.9, 0.05), Vector3(-width / 2.0 + i * width / posts, y + 0.5, front + 1.05), DARK, 0.0, false)
	# Blumenkasten
	_b.box(Vector3(width * 0.7, 0.22, 0.25), Vector3(0, y + 0.75, front + 1.2), WOOD, 0.02, false)
	for i in 4:
		var color: Color = [Color("e0483e"), Color("f2c230"), Color("e77fb0")][i % 3]
		_b.blob(Vector3.ONE * 0.17, Vector3(width * (-0.25 + i * 0.165), y + 0.95, front + 1.2), color, 0.0)


# --- Piazza ---

func _build_piazza() -> void:
	_b.at = Transform3D.IDENTITY
	# Brunnen
	_b.column(3.2, 3.2, 0.75, Vector3.ZERO, MARBLE, 12)
	_b.column(2.8, 2.8, 0.06, Vector3(0, 0.75, 0), Color("58b8d8"), 12, 0.0, false)
	_b.column(0.55, 0.4, 2.0, Vector3(0, 0.75, 0), MARBLE, 8)
	_b.column(0.5, 1.5, 0.5, Vector3(0, 2.6, 0), MARBLE, 12)
	_b.column(1.3, 1.3, 0.05, Vector3(0, 3.1, 0), Color("58b8d8"), 12, 0.0, false)
	_b.blob(Vector3(0.35, 0.6, 0.35), Vector3(0, 3.6, 0), MARBLE)
	# Marktstaende: gute Deckung mitten auf dem Platz
	_stall(Vector3(9, 0, -9), 0.0, Color("d9472f"))
	_stall(Vector3(-9, 0, 9), PI, Color("3d6f94"))
	_stall(Vector3(9.5, 0, 6), -PI / 2.0, Color("e0a030"))
	_stall(Vector3(-9.5, 0, -6), PI / 2.0, Color("4f8a4a"))
	# Waescheleinen ueber den Gassen
	for side: float in [-1.0, 1.0]:
		for z: float in [-17.8, 17.8]:
			_laundry(Vector3(33 * side, 5.4, z))
	# Blumentoepfe und Faesser an der Hauptstrasse
	_b.at = Transform3D.IDENTITY
	for side: float in [-1.0, 1.0]:
		for z: float in [-5.2, 5.2]:
			_pot(Vector3(27.2 * side, 0, z * 0.95))
			_pot(Vector3(39.3 * side, 0, z * 1.1))
		_b.column(0.45, 0.45, 1.1, Vector3(39.4 * side, 0, 7.5), WOOD, 9)
		_b.column(0.45, 0.45, 1.1, Vector3(39.3 * side, 0, -8.0), WOOD, 9)
		_b.box(Vector3(2.6, 1.2, 0.7), Vector3(29 * side, 0.6, 2.2 * side), OLD_STONE)
		_b.box(Vector3(2.6, 1.2, 0.7), Vector3(42 * side, 0.6, -2.2 * side), OLD_STONE)


func _stall(pos: Vector3, yaw: float, cloth: Color) -> void:
	_b.at = Transform3D(Basis(Vector3.UP, yaw), pos)
	_b.box(Vector3(3.4, 1.0, 1.1), Vector3(0, 0.5, 0), WOOD)
	for i in 6:
		var color: Color = [Color("e0483e"), Color("f2a030"), Color("7fae3a")][i % 3]
		_b.blob(Vector3(0.24, 0.2, 0.3), Vector3(-1.35 + i * 0.54, 1.12, 0), color, 0.02)
	for x: float in [-1.6, 1.6]:
		for z: float in [-0.9, 0.9]:
			_b.box(Vector3(0.1, 2.5, 0.1), Vector3(x, 1.25, z), WOOD, 0.02, false)
	# Gestreiftes Tuch
	for i in 6:
		_b.box(Vector3(0.63, 0.08, 2.4), Vector3(-1.575 + i * 0.63, 2.55, 0), cloth if i % 2 == 0 else MARBLE,
				0.03, false, Basis(Vector3.RIGHT, 0.16))


func _laundry(pos: Vector3) -> void:
	_b.at = Transform3D(Basis.IDENTITY, pos)
	_b.box(Vector3(0.04, 0.04, 5.6), Vector3.ZERO, DARK, 0.0, false)
	for i in 5:
		var color: Color = [Color("f4f0e6"), Color("d9472f"), Color("4a86b8"), Color("f0cf5a")][_random.randi() % 4]
		_b.box(Vector3(0.05, _random.randf_range(0.7, 1.1), 0.7), Vector3(0, -0.5, -1.9 + i * 0.95), color, 0.02, false)


func _pot(pos: Vector3) -> void:
	_b.column(0.32, 0.45, 0.7, pos, Color("c46a42"), 8, 0.03)
	_b.blob(Vector3(0.55, 0.5, 0.55), pos + Vector3(0, 1.0, 0), Color("4f9a44"), 0.03)
	_b.blob(Vector3.ONE * 0.16, pos + Vector3(0.25, 1.35, 0.2), Color("e77fb0"), 0.0)
	_b.blob(Vector3.ONE * 0.16, pos + Vector3(-0.2, 1.4, -0.1), Color("e0483e"), 0.0)


# --- Grosse Gebaeude ---

## Kirche zum Hineingehen, daneben der Glockenturm als Wahrzeichen
func _build_church(pos: Vector3) -> void:
	var place := Transform3D(Basis.IDENTITY, pos)
	var plaster := Color("f3e3c0")
	var height := 9.0
	_wall(place * Transform3D(Basis.IDENTITY, Vector3(0, 0, 10)), 12, height, [Vector4(0, 3.0, 0, 4.2)], plaster)
	_wall(place * Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -10)), 12, height, [Vector4(0, 2.2, 0, 3.0)], plaster)
	for side: float in [-1.0, 1.0]:
		var turned := Transform3D(Basis(Vector3.UP, PI / 2.0 * side), Vector3(6 * side, 0, 0))
		_wall(place * turned, 19.4, height, [Vector4(-6, 1.2, 4, 7), Vector4(-2, 1.2, 4, 7),
				Vector4(2, 1.2, 4, 7), Vector4(6, 1.2, 4, 7)], plaster)
	_b.at = place
	for side: float in [-1.0, 1.0]:
		for z: float in [-8.0, -4.0, 0.0, 4.0, 8.0]:
			_b.box(Vector3(0.7, 6.5, 0.8), Vector3(6.3 * side, 3.25, z), STONE)
		for z: float in [-5.0, 0.0, 5.0]:
			_b.column(0.45, 0.4, height, Vector3(3.6 * side, 0, z), MARBLE)
			_b.box(Vector3(2.2, 0.9, 0.5), Vector3(1.9 * side, 0.45, z + 1.6), WOOD)
	# Dach und Giebel: Der First laeuft hier entlang z, darum gedreht.
	_b.at = place * Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(0, height, 0))
	_b.roof(Vector3(20.6, 3.8, 13.4), Vector3.ZERO, TILES[0])
	_b.roof(Vector3(0.6, 4.4, 13.8), Vector3(-10.1, 0, 0), plaster)
	_b.at = place
	# Fassade: Pfeiler, Sims, Rosette, Kreuz
	for x: float in [-5.7, -2.3, 2.3, 5.7]:
		_b.box(Vector3(0.7, height, 0.35), Vector3(x, height / 2.0, 10.15), MARBLE, 0.03)
	_b.box(Vector3(12.6, 0.5, 0.7), Vector3(0, height, 10.2), MARBLE, 0.03)
	_b.at = place * Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3(0, 6.6, 10.0))
	_b.column(1.35, 1.35, 0.16, Vector3.ZERO, MARBLE, 14, 0.03, false)
	_b.column(1.05, 1.05, 0.22, Vector3.ZERO, Color("3d6f94"), 14, 0.0, false)
	_b.at = place
	_b.box(Vector3(0.18, 1.7, 0.18), Vector3(0, height + 5.1, 10.1), Color("e6b83c"), 0.03, false)
	_b.box(Vector3(0.95, 0.18, 0.18), Vector3(0, height + 5.4, 10.1), Color("e6b83c"), 0.03, false)

	# Glockenturm
	_b.at = place * Transform3D(Basis.IDENTITY, Vector3(10, 0, 5))
	_b.box(Vector3(4.4, 17, 4.4), Vector3(0, 8.5, 0), Color("e0b27a"))
	for y: float in [6.0, 11.5, 17.0]:
		_b.box(Vector3(4.9, 0.4, 4.9), Vector3(0, y, 0), MARBLE, 0.03)
	for x: float in [-1.8, 1.8]:
		for z: float in [-1.8, 1.8]:
			_b.box(Vector3(0.8, 3.8, 0.8), Vector3(x, 19.1, z), Color("e0b27a"))
	for turn in 4:
		_b.at = place * Transform3D(Basis(Vector3.UP, PI / 2.0 * turn), Vector3(10, 17.2, 5))
		_b.arch(2.8, 1.9, 3.8, 0.7, Vector3(0, 0, 1.85), Color("e0b27a"))
	_b.at = place * Transform3D(Basis.IDENTITY, Vector3(10, 21, 5))
	_b.box(Vector3(5, 0.4, 5), Vector3(0, 0.2, 0), MARBLE, 0.03)
	_b.column(3.5, 0.08, 3.6, Vector3(0, 0.4, 0), TILES[1], 4)
	_b.column(0.8, 0.35, 1.0, Vector3(0, -2.6, 0), Color("e6b83c"), 9)


## Runder Tempel mit Kuppel und Saeulenhalle, Eingang zur Piazza (Norden)
func _build_temple(pos: Vector3) -> void:
	_b.at = Transform3D(Basis(Vector3.UP, PI), pos)
	_b.column(7.2, 7.2, 8.0, Vector3.ZERO, STONE, 16)
	_b.column(7.6, 7.6, 0.5, Vector3(0, 5.6, 0), MARBLE, 16, 0.03)
	_b.column(7.6, 7.6, 0.6, Vector3(0, 8.0, 0), MARBLE, 16, 0.03)
	var radii := [6.9, 6.0, 4.5, 2.5, 0.9]
	var levels := [8.6, 10.6, 12.2, 13.4, 13.9]
	for i in 4:
		_b.column(radii[i], radii[i + 1], levels[i + 1] - levels[i], Vector3(0, levels[i], 0), Color("b9c4b4"), 16, 0.03)
	# Saeulenhalle: guter Platz zum Verteidigen
	for x: float in [-6.0, -3.6, -1.2, 1.2, 3.6, 6.0]:
		_roman_column(Vector3(x, 0, 13.4), 6.4)
	for x: float in [-6.0, 6.0]:
		_roman_column(Vector3(x, 0, 10.4), 6.4)
	_b.box(Vector3(13.6, 1.1, 8.6), Vector3(0, 6.95, 10.0), MARBLE)
	_b.at = _b.at * Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(0, 7.5, 10.0))
	_b.roof(Vector3(9.4, 2.6, 14.6), Vector3.ZERO, STONE)
	_b.at = Transform3D(Basis(Vector3.UP, PI), pos)
	_b.box(Vector3(2.8, 4.6, 0.3), Vector3(0, 2.3, 7.1), MARBLE, 0.03, false)
	_b.box(Vector3(2.1, 4.1, 0.3), Vector3(0, 2.05, 7.2), Color("5b7a63"), 0.02, false)


func _roman_column(pos: Vector3, height: float) -> void:
	_b.box(Vector3(1.4, 0.3, 1.4), pos + Vector3(0, 0.15, 0), MARBLE, 0.03)
	_b.column(0.52, 0.44, height - 0.6, pos + Vector3(0, 0.3, 0), MARBLE)
	_b.box(Vector3(1.3, 0.3, 1.3), pos + Vector3(0, height - 0.15, 0), MARBLE, 0.03)


## Halb verfallenes Amphitheater. Durch die Boegen kommt man von allen Seiten hinein.
func _build_arena(pos: Vector3) -> void:
	var count := 20
	var radius := 17.0
	var width := TAU * radius / count
	for i in count:
		var angle := TAU * i / count
		_b.at = Transform3D(Basis(Vector3.UP, angle), pos) * Transform3D(Basis.IDENTITY, Vector3(0, 0, radius))
		# Gespiegelt verfallen: hinten hoch, vorn (zum Dorf) niedrig
		var step := mini(i, count - i)
		var levels: int = [2, 3, 2, 2, 3, 2, 1, 1, 1, 0, 1][step]
		for level in levels:
			var y := level * 5.2
			for side: float in [-1.0, 1.0]:
				_b.box(Vector3((width - 3.2) / 2.0 + 0.35, 5.0, 1.6),
						Vector3(side * (width + 3.2) / 4.0, y + 2.5, 0), OLD_STONE)
			_b.arch(3.2, y + 2.6, y + 5.0, 1.6, Vector3.ZERO, OLD_STONE)
			_b.box(Vector3(width + 0.5, 0.25, 2.0), Vector3(0, y + 5.1, 0), STONE, 0.03)
		if levels == 0:
			for side: float in [-1.0, 1.0]:
				_b.box(Vector3(0.9, 1.3, 1.4), Vector3(side * 2.1, 0.65, 0), OLD_STONE)
		# Sitzreihen, mit Luecken als Eingaengen
		if i % 5 != 0:
			_b.box(Vector3(width * 0.88, 1.7, 1.6), Vector3(0, 0.85, -2.1), STONE)
			_b.box(Vector3(width * 0.8, 0.85, 1.6), Vector3(0, 0.42, -3.7), STONE)
	_b.at = Transform3D(Basis.IDENTITY, pos)
	for spot: Vector3 in [Vector3(-5, 0, -2), Vector3(5, 0, 2), Vector3(-2, 0, 5), Vector3(2, 0, -5)]:
		_b.column(0.6, 0.55, 1.5, spot, MARBLE)
	_b.box(Vector3(3.2, 1.2, 0.9), Vector3.UP * 0.6, OLD_STONE)


func _build_aqueduct(z: float) -> void:
	var step := 8.0
	for i in range(-7, 8):
		var broken := absi(i) == 3   # Hier ist es eingestuerzt, ein Hubschrauber passt durch.
		_b.at = Transform3D(Basis.IDENTITY, Vector3(i * step, 0, z))
		_b.box(Vector3(1.8, 10.0, 2.2), Vector3(-step / 2.0, 5.0, 0), OLD_STONE)
		_b.box(Vector3(2.3, 0.8, 2.7), Vector3(-step / 2.0, 0.4, 0), STONE, 0.03)
		if broken:
			_b.box(Vector3(1.8, 0.9, 1.4), Vector3(0.6, 0.35, 1.2), OLD_STONE, 0.045, true, Basis(Vector3.UP, 0.5))
			_b.box(Vector3(1.2, 0.7, 1.0), Vector3(-1.2, 0.3, -1.0), OLD_STONE, 0.045, true, Basis(Vector3.UP, -0.4))
			continue
		_b.arch(step - 1.8, 6.0, 10.0, 2.0, Vector3.ZERO, OLD_STONE)
		_b.box(Vector3(step, 0.9, 2.5), Vector3(0, 10.45, 0), STONE)
	_b.at = Transform3D(Basis.IDENTITY, Vector3(8 * step, 0, z))
	_b.box(Vector3(1.8, 10.0, 2.2), Vector3(-step / 2.0, 5.0, 0), OLD_STONE)


# --- Startplaetze und Felder ---

func _build_camp(side: float) -> void:
	_b.at = Transform3D.IDENTITY
	var cloth := Color("3f7fbf") if side < 0.0 else Color("c8452f")
	# Landeplaetze: einer im Lager, einer versteckt im Tal hinter dem Berg
	for spot: Vector3 in [Vector3(60 * side, 0, 22 * side), Vector3(121 * side, 0, 0)]:
		_b.box(Vector3(10, 0.1, 10), spot, Color("8d8a84"), 0.0)
		for x: float in [-1.4, 1.4]:
			_b.box(Vector3(0.6, 0.02, 4.2), spot + Vector3(x, 0.06, 0), MARBLE, 0.0, false)
		_b.box(Vector3(2.4, 0.02, 0.6), spot + Vector3(0, 0.06, 0), MARBLE, 0.0, false)
	# Zelte
	for z: float in [-12.0, 11.5]:
		_b.roof(Vector3(5.0, 2.7, 4.2), Vector3(63 * side, 0, z), Color("9a9a62"))
	# Fahne
	_b.column(0.12, 0.08, 8.0, Vector3(57.5 * side, 0, 8.0), MARBLE, 6, 0.03)
	_b.box(Vector3(2.6, 1.5, 0.08), Vector3((57.5 + 1.35) * side, 7.0, 8.0), cloth, 0.03, false)
	# Deckung zur Strasse hin
	for z: float in [-4.6, 0.0, 4.6]:
		_b.box(Vector3(0.9, 1.1, 2.8), Vector3((54.0 if z == 0.0 else 55.5) * side, 0.55, z), Color("b9a26c"))
	_b.box(Vector3.ONE * 1.4, Vector3(66 * side, 0.7, -8.0), WOOD)
	_b.box(Vector3.ONE * 1.0, Vector3(66 * side, 0.5, -6.6), WOOD)


func _build_fields(side: float) -> void:
	_b.at = Transform3D.IDENTITY
	# Weinreben im Norden: lange Reihen als Deckung
	for row in 5:
		var z := -68.0 - row * 3.6
		for part in 3:
			var x := (18.0 + part * 12.0) * side
			_b.box(Vector3(9.5, 1.0, 0.5), Vector3(x, 0.95, z), Color("5f9a3e"), 0.045)
			for post: float in [-4.6, 0.0, 4.6]:
				_b.box(Vector3(0.14, 1.7, 0.14), Vector3(x + post, 0.85, z), WOOD, 0.0, false)
			for i in 4:
				_b.blob(Vector3(0.14, 0.2, 0.14), Vector3(x - 3.6 + i * 2.4, 0.9, z + 0.3), Color("6b3f86"), 0.0)
	# Strohballen und Feldmauern im Sueden
	for i in 6:
		var pos := Vector3((26.0 + (i % 3) * 9.0) * side, 0.0, 60.0 + floorf(i / 3.0) * 13.0)
		_b.at = Transform3D(Basis(Vector3.UP, i * 0.7) * Basis(Vector3.RIGHT, PI / 2.0), pos + Vector3.UP * 0.95)
		_b.column(0.95, 0.95, 1.6, Vector3(0, -0.8, 0), Color("e3bd55"), 12)
	_b.at = Transform3D.IDENTITY
	for x: float in [28.0, 40.0]:
		_b.box(Vector3(8, 1.1, 0.7), Vector3(x * side, 0.55, 52.5), OLD_STONE)


# --- Baeume ---

func _build_trees() -> void:
	_b.at = Transform3D.IDENTITY
	for side: float in [-1.0, 1.0]:
		for x: float in [52.0, 70.0, 78.0, 106.0]:
			for z: float in [-7.5, 7.5]:
				_cypress(Vector3(x * side, height_at(x * side, z), z))
		for z: float in [50.0, 56.0]:
			_cypress(Vector3(5.5 * side, 0, -z + 3.0))
		for z: float in [-52.0, 50.0]:
			for x: float in [16.0, 50.0]:
				_olive(Vector3(x * side, 0, z))
	# Wald auf den Haengen. Steile Stellen und das Dorf bleiben frei.
	var planted := 0
	for attempt in 700:
		if planted >= 150:
			break
		var x := _random.randf_range(-140, 140)
		var z := _random.randf_range(-140, 140)
		var height := height_at(x, z)
		var steep := absf(height_at(x + 1.5, z) - height) + absf(height_at(x, z + 1.5) - height)
		var in_village := absf(x) < 68.0 and absf(z) < 88.0
		var landing := absf(z) < 16.0 and absf(x) > 66.0
		if in_village or landing or steep > 1.6:
			continue
		planted += 1
		var pos := Vector3(x, height - 0.2, z)
		match planted % 4:
			0: _olive(pos)
			1: _pine(pos)
			_: _cypress(pos)


func _cypress(pos: Vector3) -> void:
	var tall := _random.randf_range(3.2, 4.4)
	_b.column(0.22, 0.18, 1.2, pos, WOOD, 6, 0.03)
	_b.blob(Vector3(0.95, tall, 0.95), pos + Vector3(0, tall + 0.7, 0), Color("2f6b3c"))


## Schirmkiefer, der typische Baum in Rom
func _pine(pos: Vector3) -> void:
	var tall := _random.randf_range(5.0, 7.0)
	_b.column(0.35, 0.22, tall, pos, WOOD, 7, 0.03)
	_b.blob(Vector3(3.2, 1.1, 3.2), pos + Vector3(0, tall + 0.5, 0), Color("3f8a45"))
	_b.blob(Vector3(2.0, 0.8, 2.0), pos + Vector3(0.4, tall + 1.4, 0.2), Color("4c9c4e"))


func _olive(pos: Vector3) -> void:
	_b.column(0.32, 0.22, 1.7, pos, Color("8a7355"), 7, 0.03)
	_b.blob(Vector3(1.5, 1.1, 1.5), pos + Vector3(0, 2.4, 0), Color("8fa66a"))
	_b.blob(Vector3(0.9, 0.7, 0.9), pos + Vector3(0.7, 3.1, 0.3), Color("9fb67a"))
