class_name Toon
## Kleine Helfer, um Formen im Comic-Look zu bauen.

const TOON_SHADER := preload("res://shaders/toon.gdshader")
const OUTLINE_SHADER := preload("res://shaders/outline.gdshader")


static func material(color: Color, is_box: bool, outline := 0.03) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = TOON_SHADER
	mat.set_shader_parameter("color", color)
	if outline > 0.0:
		var line := ShaderMaterial.new()
		line.shader = OUTLINE_SHADER
		line.set_shader_parameter("width", outline)
		line.set_shader_parameter("is_box", is_box)
		mat.next_pass = line
	return mat


## Sichtbarer Quader ohne Kollision (man kann hindurchlaufen).
static func box(parent: Node, size: Vector3, pos: Vector3, color: Color, outline := 0.03) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _add_mesh(parent, mesh, pos, material(color, true, outline))


static func sphere(parent: Node, radius: float, pos: Vector3, color: Color, outline := 0.03) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	return _add_mesh(parent, mesh, pos, material(color, false, outline))


## Rohr, das nach vorn (-Z) zeigt, zum Beispiel ein Gewehrlauf.
static func tube(parent: Node, radius: float, length: float, pos: Vector3, color: Color, outline := 0.03) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mesh.radial_segments = 20
	var instance := _add_mesh(parent, mesh, pos, material(color, false, outline))
	instance.rotation.x = PI / 2.0
	return instance


## Fester Quader: sichtbar UND mit Kollision (Boden, Waende, Kisten).
static func solid_box(parent: Node, size: Vector3, pos: Vector3, color: Color, outline := 0.04) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	shape.shape = box_shape
	body.add_child(shape)
	box(body, size, Vector3.ZERO, color, outline)
	parent.add_child(body)
	return body


## Cartoon-Explosion: ein Feuerball, der aufplatzt und schrumpft.
static func explosion(parent: Node, pos: Vector3, size: float) -> void:
	var ball := sphere(parent, 1.0, pos, Color("ff8a26"), 0.0)
	sphere(ball, 0.72, Vector3(0.3, 0.4, 0.3), Color("ffe37a"), 0.0)
	var tween := ball.create_tween()
	tween.tween_property(ball, "scale", Vector3.ONE * size, 0.2)
	tween.tween_property(ball, "scale", Vector3.ONE * 0.01, 0.4)
	tween.tween_callback(ball.queue_free)


static func _add_mesh(parent: Node, mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = mat
	instance.position = pos
	parent.add_child(instance)
	return instance
