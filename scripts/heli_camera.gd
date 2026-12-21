class_name HeliCamera
extends Node3D
## Kamera des Hubschraubers. Sie dreht sofort mit der Maus, der Hubschrauber zieht nach.
## Von aussen folgt sie ihm mit etwas Verzoegerung, das laesst ihn schwer wirken.

const MOUSE_SPEED := 0.0022
const HEIGHT := 5.5               # Ueber den Rotoren, damit sie das Fadenkreuz nicht verdecken.
const MAX_LEAD := 0.75            # So weit (Radiant) darf die Maus der Nase vorauseilen.

@export var distance := 12.0
@export var speed_distance := 3.0     ## So viel weiter weg bei vollem Tempo
@export var follow_speed := 9.0       ## Niedriger = Kamera haengt staerker hinterher
@export var turn_roll := 0.03         ## Leichtes Kippen in scharfen Kurven

var yaw := 0.0
var pitch := -0.15
var inside := false               # Cockpit-Ansicht
var _roll := 0.0
var arm: SpringArm3D
var camera: Camera3D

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


func start() -> void:
	yaw = heli.rotation.y
	pitch = -0.15
	camera.fov = HeliWeapons.NORMAL_FOV
	_snap()
	camera.make_current()


func set_inside(value: bool) -> void:
	inside = value
	_snap()


func look(mouse: Vector2) -> void:
	# Beim Zoomen langsamer, sonst waere das Zielen zu zappelig.
	var speed := MOUSE_SPEED * Settings.heli_sensitivity * camera.fov / HeliWeapons.NORMAL_FOV
	turn(-mouse.x * speed)
	var up_down := mouse.y * speed * (1.0 if Settings.invert_heli else -1.0)
	pitch = clampf(pitch + up_down, -1.2, 0.6)


func turn(amount: float) -> void:
	var lead := angle_difference(heli.rotation.y, yaw) + amount
	yaw = heli.rotation.y + clampf(lead, -MAX_LEAD, MAX_LEAD)


## Position nachziehen, laeuft zusammen mit der Flugphysik.
func update(delta: float) -> void:
	if inside:
		arm.spring_length = 0.0
		global_position = _wanted_position()
	else:
		var wanted := _wanted_position()
		if global_position.distance_to(wanted) > 15.0:
			_snap()
		global_position = global_position.lerp(wanted, 1.0 - exp(-follow_speed * delta))
		var speed := clampf(heli.velocity.length() / heli.flight.max_forward_speed, 0.0, 1.0)
		arm.spring_length = lerpf(arm.spring_length, distance + speed_distance * speed, 1.0 - exp(-3.0 * delta))


## Drehen passiert bei jedem Bild, damit die Maus auch auf schnellen Monitoren fluessig bleibt.
func _process(delta: float) -> void:
	if not camera.current:
		return
	var wanted := 0.0 if inside else heli.flight.yaw_rate * turn_roll
	_roll = lerpf(_roll, wanted, 1.0 - exp(-5.0 * delta))
	global_rotation = Vector3(pitch, yaw, _roll)


func _wanted_position() -> Vector3:
	if inside:
		return heli.global_transform * HeliCockpit.EYE
	return heli.global_position + Vector3.UP * HEIGHT


func _snap() -> void:
	global_position = _wanted_position()
	global_rotation = Vector3(pitch, yaw, 0.0)
	arm.spring_length = 0.0 if inside else distance
