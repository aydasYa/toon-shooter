class_name Player
extends CharacterBody3D
## Eine Spielfigur. Die eigene Figur hoert auf Tastatur und Maus,
## die Figuren der anderen folgen nur den Daten aus dem Netzwerk.
## Uebungsgegner werden vom Server gesteuert.

# Diese Werte darfst du gefahrlos aendern und ausprobieren:
const WALK_SPEED := 5.5
const SPRINT_SPEED := 8.5
const JUMP_SPEED := 6.0
const GRAVITY := 16.0
const ACCELERATION := 50.0
const MOUSE_SPEED := 0.0025
const NORMAL_FOV := 75.0
const CAMERA_DISTANCE := 3.2
const SHOULDER := Vector3(0.7, 0.2, 0.0)

# In den Modellen kommen zuerst 6 Teile linkes Bein, dann 6 Teile rechtes Bein.
const LEG_PARTS := 6

# Diese drei Werte schickt Godot automatisch an alle (siehe Sync in player.tscn).
var sync_position := Vector3.ZERO
var sync_yaw := 0.0
var sync_pitch := 0.0

var class_id := Classes.SOLDIER
var team := Classes.BLUE
var is_dummy := false
var alive := true
var vehicle: Helicopter   # Der Hubschrauber, in dem man gerade sitzt.

var _first_person := false
var _cooldown := 0.0
var _walk_time := 0.0
var _dummy_time := 0.0
var _legs: Array[Node3D] = []
var _hand_gun: Node3D   # Waffe, die man nur in der Ich-Perspektive sieht.

@onready var model: Node3D = $Model
@onready var head: Node3D = $Head
@onready var arm: SpringArm3D = $Head/Arm
@onready var camera: Camera3D = $Head/Arm/Camera
@onready var shape: CollisionShape3D = $Shape
@onready var rules: Rules = $"../../Rules"
@onready var ui: GameUI = $"../../UI"


func _ready() -> void:
	_build_model()
	arm.add_excluded_object(get_rid())
	if _is_mine():
		camera.make_current()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_apply_camera_mode()


func eye_position() -> Vector3:
	return head.global_position


## Ist das die Figur, die an DIESEM PC gespielt wird?
func _is_mine() -> bool:
	return is_multiplayer_authority() and not is_dummy


# --- Eingabe ---

func _unhandled_input(event: InputEvent) -> void:
	if not _is_mine() or not _has_control():
		return
	if event.is_action_pressed("use"):
		_enter_or_exit()
	if vehicle:
		return
	if event is InputEventMouseMotion:
		# Beim Zielen dreht die Maus langsamer, sonst waere der Zoom unspielbar.
		var speed := MOUSE_SPEED * Settings.mouse_sensitivity * camera.fov / NORMAL_FOV
		rotation.y -= event.relative.x * speed
		head.rotation.x = clampf(head.rotation.x - event.relative.y * speed, -1.4, 1.4)
	elif event.is_action_pressed("camera"):
		_first_person = not _first_person
		_apply_camera_mode()


func _has_control() -> bool:
	return Net.test_mode or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
	_check_vehicle()
	if _is_mine():
		_update_hint()
	if vehicle:
		position = vehicle.global_position
		if _is_mine():
			sync_position = position
		return
	if not is_multiplayer_authority():
		_follow_network(delta)
	elif alive:
		if is_dummy:
			_walk_dummy(delta)
		else:
			_control_self(delta)
		sync_position = position
		sync_yaw = rotation.y
		sync_pitch = head.rotation.x
	_animate_legs(delta)


# --- Hubschrauber ---

func _enter_or_exit() -> void:
	if vehicle:
		vehicle.request_exit.rpc_id(1)
		return
	var heli := _heli_nearby()
	if heli:
		heli.request_enter.rpc_id(1)


func _heli_nearby() -> Helicopter:
	for heli: Helicopter in get_tree().get_nodes_in_group("helicopters"):
		if heli.can_enter(self):
			return heli
	return null


## Der Server bestimmt den Piloten. Hier merken wir nur, ob sich das geaendert hat.
func _check_vehicle() -> void:
	var current := Helicopter.piloted_by(get_tree(), name.to_int())
	if current == vehicle:
		return
	var old := vehicle
	vehicle = current
	if old:
		teleport(old.exit_position())
		rotation.y = old.rotation.y
	if _is_mine():
		if vehicle:
			vehicle.use_camera()
		else:
			camera.make_current()
	_refresh()


func _update_hint() -> void:
	ui.show_heli(vehicle)
	if vehicle:
		ui.show_hint("Space: up   Shift: down   Left mouse: gun   F: rocket   Right mouse: zoom   V: cockpit   E: exit")
	elif not alive:
		ui.show_hint("You are out! Back in a moment ...")
	elif _heli_nearby():
		ui.show_hint("E: Fly helicopter")
	else:
		ui.show_hint("")


# --- Laufen und schiessen ---

func _control_self(delta: float) -> void:
	var stick := Vector2.ZERO
	var control := _has_control()
	if control:
		stick = Input.get_vector("left", "right", "forward", "back")
	var aiming := control and Input.is_action_pressed("aim")
	var sprinting := Input.is_action_pressed("sprint") and not aiming
	var speed := SPRINT_SPEED if sprinting else WALK_SPEED
	_walk(stick, speed, delta)
	if control and is_on_floor() and Input.is_action_just_pressed("jump"):
		velocity.y = JUMP_SPEED

	var data := Classes.LIST[class_id]
	var fov: float = data.zoom_fov if aiming else NORMAL_FOV
	camera.fov = lerpf(camera.fov, fov, 1.0 - exp(-15.0 * delta))

	_cooldown -= delta
	if control and Input.is_action_pressed("shoot") and _cooldown <= 0.0:
		_cooldown = data.gap
		rules.request_shot.rpc_id(1, Rules.aim_point(camera, arm, self))


## Uebungsgegner laufen einfach im Kreis und schiessen nicht zurueck.
func _walk_dummy(delta: float) -> void:
	_dummy_time += delta
	rotation.y += 0.7 * delta
	# Ab und zu stehen bleiben, dann sind sie leichter zu treffen.
	var walking := fmod(_dummy_time, 6.0) < 4.0
	_walk(Vector2(0.0, -1.0 if walking else 0.0), WALK_SPEED * 0.5, delta)


func _walk(stick: Vector2, speed: float, delta: float) -> void:
	var class_speed: float = Classes.LIST[class_id].speed
	var wish := basis * Vector3(stick.x, 0.0, stick.y) * speed * class_speed
	velocity.x = move_toward(velocity.x, wish.x, ACCELERATION * delta)
	velocity.z = move_toward(velocity.z, wish.z, ACCELERATION * delta)
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	move_and_slide()


## Fremde Figuren gleiten zur neuesten Position, damit sie nicht ruckeln.
func _follow_network(delta: float) -> void:
	var weight := 1.0 - exp(-20.0 * delta)
	velocity = (sync_position - position) * 20.0
	position = position.lerp(sync_position, weight)
	rotation.y = lerp_angle(rotation.y, sync_yaw, weight)
	head.rotation.x = lerp_angle(head.rotation.x, sync_pitch, weight)


# --- Wird vom Server ausgeloest (siehe rules.gd) ---

func set_alive(value: bool) -> void:
	alive = value
	_refresh()


func _refresh() -> void:
	shape.set_deferred("disabled", not alive or vehicle != null)
	_apply_camera_mode()


func teleport(pos: Vector3) -> void:
	position = pos
	sync_position = pos
	velocity = Vector3.ZERO


## Leuchtspur vom Lauf bis zum Einschlag, nur fuers Auge.
func show_shot(end: Vector3) -> void:
	var start: Vector3 = model.global_transform * Classes.LIST[class_id].muzzle
	if vehicle:
		start = vehicle.muzzle_position()
	elif _hand_gun.is_visible_in_tree():
		start = _hand_gun.global_transform * Vector3(0.0, 0.0, -0.55)
	var length := start.distance_to(end)
	if length < 0.1:
		return
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.04, 0.04, length)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("ffe37a")
	var trail := MeshInstance3D.new()
	trail.mesh = mesh
	trail.material_override = mat
	get_tree().current_scene.add_child(trail)
	var up := Vector3.RIGHT if absf(start.direction_to(end).y) > 0.99 else Vector3.UP
	trail.look_at_from_position((start + end) / 2.0, end, up)
	Toon.sphere(trail, 0.12, Vector3(0.0, 0.0, -length / 2.0), Color("ff9d2e"), 0.0)
	get_tree().create_timer(0.06).timeout.connect(trail.queue_free)


# --- Aussehen ---

func _apply_camera_mode() -> void:
	var own_first_person := _is_mine() and _first_person
	arm.spring_length = 0.0 if own_first_person else CAMERA_DISTANCE
	arm.position = Vector3.ZERO if own_first_person else SHOULDER
	model.visible = alive and vehicle == null and not own_first_person
	_hand_gun.visible = alive and vehicle == null and own_first_person


func _build_model() -> void:
	var figure := Classes.load_model(class_id, team)
	model.add_child(figure)
	# Die Modelle schauen nach +Z, in Godot ist vorne aber -Z.
	figure.rotation.y = PI
	# Je nach Import steckt die Figur noch in einem Extra-Knoten.
	var body: Node3D = figure
	while body.get_child_count() == 1:
		body = body.get_child(0)

	var parts := body.get_children()
	if parts.size() > LEG_PARTS * 2:
		_legs.append(_make_leg(body, parts.slice(0, LEG_PARTS)))
		_legs.append(_make_leg(body, parts.slice(LEG_PARTS, LEG_PARTS * 2)))
		if class_id == Classes.SNIPER:
			# Das Gewehr steht im Modell aufrecht daneben. Hier zeigt es nach vorn.
			var rifle: Node3D = parts[-1]
			rifle.transform = Transform3D(
					Basis(Vector3.LEFT, Vector3.BACK, Vector3.UP), Vector3(-0.2, 1.1, -0.35))
	_hand_gun = _build_gun(camera, Vector3(0.28, -0.25, -0.6))


## Haengt alle Teile eines Beins an einen Drehpunkt in der Huefte,
## damit es beim Laufen schwingen kann.
func _make_leg(body: Node3D, parts: Array) -> Node3D:
	var hip := Node3D.new()
	hip.position = Vector3(0.0, 0.8, 0.0)
	body.add_child(hip)
	for part: Node3D in parts:
		var place := part.transform
		body.remove_child(part)
		hip.add_child(part)
		part.transform = hip.transform.affine_inverse() * place
	return hip


func _build_gun(parent: Node3D, pos: Vector3) -> Node3D:
	var gun := Node3D.new()
	gun.position = pos
	parent.add_child(gun)
	Toon.box(gun, Vector3(0.09, 0.14, 0.6), Vector3.ZERO, Color("50565f"), 0.012)
	Toon.box(gun, Vector3(0.05, 0.05, 0.3), Vector3(0.0, 0.02, -0.42), Color("2d3138"), 0.012)
	Toon.box(gun, Vector3(0.07, 0.2, 0.1), Vector3(0.0, -0.15, -0.05), Color("8a5a33"), 0.012)
	return gun


func _animate_legs(delta: float) -> void:
	if _legs.is_empty():
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	_walk_time += speed * delta * 2.0
	var swing := sin(_walk_time) * clampf(speed / WALK_SPEED, 0.0, 1.0) * 0.6
	_legs[0].rotation.x = swing
	_legs[1].rotation.x = -swing
