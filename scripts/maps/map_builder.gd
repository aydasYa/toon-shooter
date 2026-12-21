class_name MapBuilder
extends RefCounted
## Sammelt viele einfache Formen und macht am Ende EIN Modell daraus.
## Tausende einzelne Teile waeren fuer die Grafikkarte viel langsamer.
## "at" ist der aktuelle Platz: Alle Formen werden von dort aus gebaut.

const LINE := 0.045   # Dicke der schwarzen Comic-Linie in Metern

var at := Transform3D.IDENTITY

var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _line_points := PackedVector3Array()
var _shapes: Array[Shape3D] = []
var _places: Array[Transform3D] = []


# --- Formen ---

func box(size: Vector3, pos: Vector3, color: Color, line := LINE, solid := true, turn := Basis.IDENTITY) -> void:
	var place := at * Transform3D(turn, pos)
	var points := PackedVector3Array()
	for i in 8:
		points.append(place * (size * 0.5 * Vector3(
				1 if i & 1 else -1, 1 if i & 2 else -1, 1 if i & 4 else -1)))
	_add_hull(points, [[0, 1, 3, 2], [4, 5, 7, 6], [0, 1, 5, 4], [2, 3, 7, 6], [0, 2, 6, 4], [1, 3, 7, 5]], color, line)
	if solid:
		var shape := BoxShape3D.new()
		shape.size = size
		_shapes.append(shape)
		_places.append(place)


## Satteldach. pos ist die Mitte unten, der First laeuft entlang x.
## inset > 0 schraegt auch die Giebel ab (Walmdach).
func roof(size: Vector3, pos: Vector3, color: Color, inset := 0.0, line := LINE) -> void:
	var x := size.x / 2.0
	var z := size.z / 2.0
	_hull([Vector3(-x, 0, -z), Vector3(x, 0, -z), Vector3(x, 0, z), Vector3(-x, 0, z),
			Vector3(-x + inset, size.y, 0), Vector3(x - inset, size.y, 0)], pos,
			[[0, 1, 2, 3], [3, 2, 5, 4], [0, 1, 5, 4], [0, 3, 4], [1, 2, 5]], color, line, true)


## Saeule, Kegel oder Turmdach. pos ist die Mitte unten.
func column(bottom: float, top: float, height: float, pos: Vector3, color: Color,
		sides := 10, line := LINE, solid := true) -> void:
	_rings([bottom, top], [0.0, height], Vector3.ONE, pos, color, sides, line, solid)


## Rundliche Form, zum Beispiel eine Baumkrone. pos ist die Mitte. Man kann hindurchlaufen.
func blob(radius: Vector3, pos: Vector3, color: Color, line := LINE) -> void:
	var radii := []
	var heights := []
	for angle: float in [-72.0, -36.0, 0.0, 36.0, 72.0]:
		radii.append(cos(deg_to_rad(angle)))
		heights.append(sin(deg_to_rad(angle)))
	_rings(radii, heights, radius, pos, color, 9, line, false)


## Mauerstueck ueber einem Rundbogen: Oeffnung "width" breit, der Bogen beginnt bei "spring".
func arch(width: float, spring: float, height: float, depth: float, pos: Vector3, color: Color, line := LINE) -> void:
	var radius := width / 2.0
	var steps := 6
	var z := depth / 2.0
	for i in steps:
		var a := PI * i / steps
		var b := PI * (i + 1) / steps
		var x1 := -cos(a) * radius
		var x2 := -cos(b) * radius
		var y1 := spring + sin(a) * radius
		var y2 := spring + sin(b) * radius
		_hull([Vector3(x1, y1, -z), Vector3(x2, y2, -z), Vector3(x2, height, -z), Vector3(x1, height, -z),
				Vector3(x1, y1, z), Vector3(x2, y2, z), Vector3(x2, height, z), Vector3(x1, height, z)], pos,
				[[0, 1, 2, 3], [4, 5, 6, 7], [0, 1, 5, 4], [3, 2, 6, 7], [0, 3, 7, 4], [1, 2, 6, 5]],
				color, line, true)


## Ein Dreieck ohne Linie, fuer die Landschaft. a, b, c im Uhrzeigersinn von oben gesehen.
func triangle(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var normal := (c - a).cross(b - a).normalized()
	for point: Vector3 in [a, b, c]:
		_points.append(point)
		_normals.append(normal)
		_colors.append(color)


## Feste Form ohne Aussehen, zum Beispiel eine unsichtbare Wand oder der Boden.
func shape_only(shape: Shape3D, pos := Vector3.ZERO) -> void:
	_shapes.append(shape)
	_places.append(Transform3D(Basis.IDENTITY, pos))


# --- Fertigstellen ---

func finish(parent: Node3D) -> void:
	var look := ShaderMaterial.new()
	look.shader = preload("res://shaders/toon_map.gdshader")
	_add_mesh(parent, _points, _normals, _colors, look)
	var line := StandardMaterial3D.new()
	line.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line.albedo_color = Color("26232b")
	var lines := _add_mesh(parent, _line_points, PackedVector3Array(), PackedColorArray(), line)
	lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var body := StaticBody3D.new()
	for i in _shapes.size():
		var holder := CollisionShape3D.new()
		holder.shape = _shapes[i]
		holder.transform = _places[i]
		body.add_child(holder)
	parent.add_child(body)


func triangle_count() -> int:
	return int((_points.size() + _line_points.size()) / 3.0)


func _add_mesh(parent: Node3D, points: PackedVector3Array, normals: PackedVector3Array,
		colors: PackedColorArray, material: Material) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	if not normals.is_empty():
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	parent.add_child(instance)
	return instance


# --- Innenleben ---

## Gestapelte Ringe, unten und oben ein Deckel.
func _rings(radii: Array, heights: Array, stretch: Vector3, pos: Vector3, color: Color,
		sides: int, line: float, solid: bool) -> void:
	var points := []
	for ring in radii.size():
		for i in sides:
			var angle := TAU * (i + 0.5) / sides
			points.append(Vector3(cos(angle) * radii[ring], heights[ring], sin(angle) * radii[ring]) * stretch)
	var faces := [range(sides), range((radii.size() - 1) * sides, radii.size() * sides)]
	for ring in radii.size() - 1:
		for i in sides:
			var a: int = ring * sides + i
			var b: int = ring * sides + (i + 1) % sides
			faces.append([a, b, b + sides, a + sides])
	_hull(points, pos, faces, color, line, solid)


func _hull(points: Array, pos: Vector3, faces: Array, color: Color, line: float, solid: bool) -> void:
	var placed := PackedVector3Array()
	for point: Vector3 in points:
		placed.append(at * (pos + point))
	_add_hull(placed, faces, color, line)
	if solid:
		var shape := ConvexPolygonShape3D.new()
		shape.points = placed
		_shapes.append(shape)
		_places.append(Transform3D.IDENTITY)


## Eine Form ohne Dellen (konvex). Die schwarze Linie ist dieselbe Form, etwas groesser
## und nach innen gestuelpt: Man sieht von ihr nur den Rand.
func _add_hull(points: PackedVector3Array, faces: Array, color: Color, line: float) -> void:
	var center := Vector3.ZERO
	for point in points:
		center += point
	center /= points.size()
	var around: Array[Array] = []   # Zu jeder Ecke die Richtungen ihrer Flaechen
	for i in points.size():
		around.append([])

	var sorted: Array[Array] = []
	for face: Array in faces:
		var normal := (points[face[2]] - points[face[0]]).cross(points[face[1]] - points[face[0]]).normalized()
		if normal.dot(points[face[0]] - center) < 0.0:
			normal = -normal
			face = face.duplicate()
			face.reverse()
		sorted.append(face)
		for index: int in face:
			around[index].append(normal)
		for i in range(1, face.size() - 1):
			for index: int in [face[0], face[i], face[i + 1]]:
				_points.append(points[index])
				_normals.append(normal)
				_colors.append(color)
	if line <= 0.0:
		return

	var bigger := PackedVector3Array()
	for i in points.size():
		var way := Vector3.ZERO
		for normal: Vector3 in around[i]:
			way += normal
		way = way.normalized()
		var least := 1.0
		for normal: Vector3 in around[i]:
			least = minf(least, way.dot(normal))
		bigger.append(points[i] + way * line / maxf(least, 0.5))
	for face in sorted:
		for i in range(1, face.size() - 1):
			for index: int in [face[0], face[i + 1], face[i]]:
				_line_points.append(bigger[index])
