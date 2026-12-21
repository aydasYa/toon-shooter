class_name Limb
extends Node3D
## Ein Arm oder Bein aus zwei Knochen. Man sagt nur, wo Anfang (Schulter/Huefte)
## und Ende (Hand/Fuss) sind. Wo Ellbogen oder Knie hingehoeren, wird ausgerechnet.
## Diese Technik heisst "Inverse Kinematik" (IK).

var middle := Vector3.ZERO    # Ellbogen oder Knie
var end := Vector3.ZERO       # Hand oder Fussgelenk

var _length_a := 0.3
var _length_b := 0.3
var _bone_a: MeshInstance3D
var _bone_b: MeshInstance3D
var _joints: Array[MeshInstance3D] = []


static func create(lengths: Vector2, radii: Array, mat_a: Material, mat_b: Material) -> Limb:
	var limb := Limb.new()
	limb._length_a = lengths.x
	limb._length_b = lengths.y
	limb._bone_a = limb._bone(radii[0], radii[1], mat_a)
	limb._bone_b = limb._bone(radii[1], radii[2], mat_b)
	for i in 3:
		var ball := SphereMesh.new()
		ball.radius = radii[i]
		ball.height = radii[i] * 2.0
		limb._joints.append(limb._show(ball, mat_a if i < 2 else mat_b))
	return limb


## pole = in welche Richtung das Gelenk knicken soll.
func pose(from: Vector3, to: Vector3, pole: Vector3) -> void:
	var a := _length_a
	var b := _length_b
	var distance := maxf(from.distance_to(to), 0.001)
	# Zu weit weg? Dann streckt sich das Glied etwas, wie im Zeichentrick.
	if distance > (a + b) * 0.999:
		var stretch := distance / ((a + b) * 0.999)
		a *= stretch
		b *= stretch
	var axis := (to - from) / distance
	# Kosinussatz: aus drei Seitenlaengen den Winkel eines Dreiecks berechnen.
	var along := clampf((a * a - b * b + distance * distance) / (2.0 * distance), -a, a)
	var height := sqrt(maxf(0.0, a * a - along * along))
	var side := pole - axis * pole.dot(axis)
	side = side.normalized() if side.length() > 0.001 else Vector3.ZERO
	middle = from + axis * along + side * height
	end = to
	_place(_bone_a, from, middle)
	_place(_bone_b, middle, to)
	_joints[0].position = from
	_joints[1].position = middle
	_joints[2].position = to


func _bone(radius_from: float, radius_to: float, mat: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius_from
	mesh.top_radius = radius_to
	mesh.height = 1.0
	mesh.cap_top = false
	mesh.cap_bottom = false
	mesh.radial_segments = 20
	return _show(mesh, mat)


func _show(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = mat
	add_child(instance)
	return instance


func _place(bone: MeshInstance3D, from: Vector3, to: Vector3) -> void:
	var span := to - from
	var length := maxf(span.length(), 0.001)
	var turn := Basis(Quaternion(Vector3.UP, span / length))
	bone.transform = Transform3D(turn * Basis.from_scale(Vector3(1, length, 1)), (from + to) / 2.0)
