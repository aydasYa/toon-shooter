class_name HeliCamera
extends Node3D
## Kamera des Hubschraubers. Sie dreht sofort mit der Maus, der Hubschrauber zieht nach.
## Von aussen folgt sie ihm mit etwas Verzoegerung, das laesst ihn schwer wirken.
## Wechsel (Einsteigen, Cockpit) gleiten weich, statt zu springen.

const MOUSE_SPEED := 0.0022
const HEIGHT := 5.5               # Ueber den Rotoren, damit sie das Fadenkreuz nicht verdecken.
const MAX_LEAD := 0.75            # So weit (Radiant) darf die Maus der Nase vorauseilen.

@export var distance := 12.0
@export var speed_distance := 3.0     ## So viel weiter weg bei vollem Tempo
@export var follow_speed := 9.0       ## Niedriger = Kamera haengt staerker hinterher
@export var turn_roll := 0.03         ## Leichtes Kippen in scharfen Kurven
@export var cockpit_seconds := 0.25   ## Dauer der Fahrt ins Cockpit und zurueck
@export var enter_seconds := 0.5      ## Dauer der Fahrt beim Einsteigen

var yaw := 0.0
var pitch := -0.15
var inside := false               # Cockpit-Ansicht gewaehlt
var arm: SpringArm3D
var camera: Camera3D

var _follow := Vector3.ZERO       # Traege Position ueber dem Hubschrauber
var _length := 12.0
var _roll := 0.0
var _cockpit := 0.0               # 0 = aussen, 1 = im Cockpit angekommen
var _was_in := false
var _entering := 0.0              # 1 = gerade eingestiegen, sinkt auf 0
var _entered_from := Transform3D()

@onready var heli: Helicopter = get_parent()


func _ready() -> void:
	top_level = true   # Bewegt sich eigenstaendig, nicht starr mit dem Hubschrauber.
	arm = SpringArm3D.new()
	arm.add_excluded_object(heli.get_rid())
	arm.spring_length = distance
	add_child(arm)
	camera = Camera3D.new()
	camera.fov = HeliWeapons.NORMAL_FOV
	arm.add_child(camera)


## Einsteigen: von der bisherigen Kamera weich hierher gleiten.
func start() -> void:
	var old := get_viewport().get_camera_3d()
	_entered_from = old.global_transform if old else global_transform
	_entering = 1.0 if old else 0.0
	_was_in = false
	yaw = heli.rotation.y
	pitch = -0.15
	_cockpit = 1.0 if inside else 0.0
	_follow = _outside_position()
	_length = distance
	camera.fov = HeliWeapons.NORMAL_FOV
	_place()
	camera.make_current()


func set_inside(value: bool) -> void:
	inside = value


## Erst wenn die Kamera angekommen ist, wird die Aussenhuelle gegen das Cockpit getauscht.
func in_cockpit() -> bool:
	return inside and _cockpit >= 1.0 and _entering <= 0.0


func look(mouse: Vector2) -> void:
	# Beim Zoomen langsamer, sonst waere das Zielen zu zappelig.
	var speed := MOUSE_SPEED * Settings.heli_sensitivity * camera.fov / HeliWeapons.NORMAL_FOV
	turn(-mouse.x * speed)
	var up_down := mouse.y * speed * (1.0 if Settings.invert_heli else -1.0)
	pitch = clampf(pitch + up_down, -1.2, 0.6)


func turn(amount: float) -> void:
	var lead := angle_difference(heli.rotation.y, yaw) + amount
	yaw = heli.rotation.y + clampf(lead, -MAX_LEAD, MAX_LEAD)


## Laeuft bei jedem Bild, damit es auch auf schnellen Monitoren fluessig bleibt.
func _process(delta: float) -> void:
	if not camera.current:
		return
	var wanted := _outside_position()
	if _follow.distance_to(wanted) > 15.0:
		_follow = wanted
	_follow = _follow.lerp(wanted, 1.0 - exp(-follow_speed * delta))
	var speed := clampf(heli.velocity.length() / heli.flight.max_forward_speed, 0.0, 1.0)
	_length = lerpf(_length, distance + speed_distance * speed, 1.0 - exp(-3.0 * delta))
	var roll := 0.0 if inside else heli.flight.yaw_rate * turn_roll
	_roll = lerpf(_roll, roll, 1.0 - exp(-5.0 * delta))

	_cockpit = move_toward(_cockpit, 1.0 if inside else 0.0, delta / cockpit_seconds)
	_entering = move_toward(_entering, 0.0, delta / enter_seconds)
	if _was_in != in_cockpit():
		_was_in = in_cockpit()
		heli.apply_view()
	_place()


func _place() -> void:
	var blend := smoothstep(0.0, 1.0, _cockpit)
	var look_basis := Basis.from_euler(Vector3(pitch, yaw, _roll))
	var target := _follow.lerp(heli.smooth_transform() * HeliCockpit.EYE, blend)
	var back := smoothstep(0.0, 1.0, _entering)
	arm.spring_length = _length * (1.0 - blend) * (1.0 - back)
	if back > 0.0:
		target = target.lerp(_entered_from.origin, back)
		look_basis = Basis(look_basis.get_rotation_quaternion().slerp(
				_entered_from.basis.get_rotation_quaternion(), back))
	global_transform = Transform3D(look_basis, target)


func _outside_position() -> Vector3:
	return heli.smooth_transform().origin + Vector3.UP * HEIGHT
