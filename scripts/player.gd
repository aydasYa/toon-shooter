class_name Player
extends CharacterBody3D
## Eine Spielfigur. Die eigene Figur hoert auf Tastatur und Maus,
## die Figuren der anderen folgen nur den Daten aus dem Netzwerk.
## Bots werden vom Server gesteuert, siehe bot_brain.gd.
## Aussehen und Bewegungen: figure.gd. Schiessen und Nachladen: player_weapons.gd.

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

# Ausdauer
const MAX_STAMINA := 100.0
const SPRINT_COST := 20.0      # pro Sekunde, reicht also fuer 5 Sekunden
const JUMP_COST := 20.0        # pro Sprung
const STAMINA_REGAIN := 25.0   # pro Sekunde
const STAMINA_PAUSE := 0.8     # So lange nach der letzten Anstrengung erholt man sich noch nicht.
const SPRINT_AGAIN := 25.0     # Ganz ausser Atem? Erst ab hier darf man wieder sprinten.

# Diese Werte schickt Godot automatisch an alle (siehe Sync in player.tscn).
var sync_position := Vector3.ZERO
var sync_yaw := 0.0
var sync_pitch := 0.0
var sync_state := 0            # Vier Ja/Nein-Werte in einer Zahl, siehe _pack_state().

var class_id := Classes.SOLDIER
var team := Classes.BLUE
var is_dummy := false
var alive := true
var vehicle: Helicopter        # Der Hubschrauber, in dem man gerade sitzt.
var stamina := MAX_STAMINA
var aiming := false
var sprinting := false
var figure: Figure
var arms: FirstPerson          # Arme und Waffe, die man nur in der Ich-Perspektive sieht.
var weapons: PlayerWeapons

var _first_person := false
var _scoped := false           # Blick durch das Zielfernrohr
var _exhausted := false
var _rest_time := 0.0
var _aim_blend := 0.0
var _sprint_blend := 0.0
var _step_way := 0.0
var _grounded := true
var _dummy_time := 0.0
var brain: BotBrain            # Nur Bots, und nur auf dem Server.
var alive_since := 0           # Zeitpunkt des letzten Einstiegs in Millisekunden

@onready var model: Node3D = $Model
@onready var head: Node3D = $Head
@onready var arm: SpringArm3D = $Head/Arm
@onready var camera: Camera3D = $Head/Arm/Camera
@onready var shape: CollisionShape3D = $Shape
@onready var rules: Rules = $"../../Rules"
@onready var ui: GameUI = $"../../UI"


func _ready() -> void:
	figure = Figure.new()
	model.add_child(figure)
	figure.setup(class_id, team)
	arms = FirstPerson.new()
	camera.add_child(arms)
	arms.setup(Classes.LIST[class_id].weapon, figure.sleeve_material, figure.glove_material)
	weapons = PlayerWeapons.new()
	weapons.name = "Weapons"   # Fester Name, damit das Netzwerk ihn findet.
	add_child(weapons)
	arm.add_excluded_object(get_rid())
	alive_since = Time.get_ticks_msec()
	if is_dummy and is_multiplayer_authority():
		brain = BotBrain.new(self)
	if is_mine():
		camera.make_current()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_apply_camera_mode()


func eye_position() -> Vector3:
	return head.global_position


## Hier verlaesst das Geschoss sichtbar die Waffe.
func muzzle_position() -> Vector3:
	return arms.muzzle_position() if arms.is_visible_in_tree() else figure.muzzle_position()


## Ist das die Figur, die an DIESEM PC gespielt wird?
func is_mine() -> bool:
	return is_multiplayer_authority() and not is_dummy


# --- Eingabe ---

func _unhandled_input(event: InputEvent) -> void:
	if not is_mine() or not _has_control():
		return
	if event.is_action_pressed("use"):
		_enter_or_exit()
	if vehicle:
		return
	if event is InputEventMouseMotion:
		look(event.relative)
	elif event.is_action_pressed("camera"):
		_first_person = not _first_person
		_apply_camera_mode()
	elif alive:
		weapons.handle_event(event)


func look(mouse: Vector2) -> void:
	# Beim Zielen dreht die Maus langsamer, sonst waere der Zoom unspielbar.
	var speed := MOUSE_SPEED * Settings.mouse_sensitivity * camera.fov / NORMAL_FOV
	rotation.y -= mouse.x * speed
	var up_down := mouse.y * speed * (1.0 if Settings.invert_foot else -1.0)
	head.rotation.x = clampf(head.rotation.x + up_down, -1.4, 1.4)


func _has_control() -> bool:
	return Net.test_mode or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
	_check_vehicle()
	if vehicle:
		aiming = false
		position = vehicle.global_position
		if is_mine():
			sync_position = position
			_recover(delta)
	elif not is_multiplayer_authority():
		_follow_network(delta)
	elif alive:
		if is_dummy and BotBrain.attack:
			brain.think(delta)
		elif is_dummy:
			_walk_dummy(delta)
		else:
			_control_self(delta)
		_grounded = is_on_floor()
		sync_position = position
		sync_yaw = rotation.y
		sync_pitch = head.rotation.x
		sync_state = _pack_state()
	else:
		aiming = false
	_animate(delta)
	if is_mine():
		_update_ui()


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
	if is_mine():
		if vehicle:
			vehicle.use_camera()
		else:
			camera.make_current()
	_refresh()


func _update_ui() -> void:
	# Von aussen zoomt Zielen nur heran. Durchs Visier schaut man nur in der Ich-Perspektive.
	var scoped := _first_person and aiming and not weapons.knife_out \
			and weapons.gun_kind() == "sniper" and weapons.reload_progress() < 0.0 \
			and weapons.throw_progress() < 0.0
	if scoped != _scoped:
		_scoped = scoped
		_apply_camera_mode()
	var through_sight := arms.visible and not weapons.knife_out and _aim_blend > 0.8
	ui.show_aim(_scoped, alive and not _scoped and not through_sight)
	ui.show_heli(vehicle)
	ui.show_weapon(null if vehicle or not alive else weapons)
	ui.show_stamina(stamina / MAX_STAMINA, _exhausted)
	if vehicle:
		ui.show_hint("Space: up   Shift: down   Ctrl: brake   Left mouse: fire   Q: minigun / rockets   Right mouse: zoom   V: cockpit   E: exit")
	elif not alive:
		ui.show_hint("You are out! Back in a moment ...")
	elif _heli_nearby():
		ui.show_hint("E: Fly helicopter")
	else:
		ui.show_hint("Shift: sprint   Space: jump   Right mouse: aim   R: reload   Q: gun / knife   G: grenades   V: view")


# --- Laufen und schiessen ---

func _control_self(delta: float) -> void:
	var stick := Vector2.ZERO
	var control := _has_control()
	if control:
		stick = Input.get_vector("left", "right", "forward", "back")
	aiming = control and Input.is_action_pressed("aim")
	sprinting = control and Input.is_action_pressed("sprint") and not aiming \
			and stick != Vector2.ZERO and not _exhausted and not Input.is_action_pressed("shoot")
	if sprinting:
		_use_stamina(SPRINT_COST * delta)
	else:
		_recover(delta)
	walk(stick, SPRINT_SPEED if sprinting else WALK_SPEED, delta)
	if control and is_on_floor() and Input.is_action_just_pressed("jump") and stamina >= JUMP_COST:
		velocity.y = JUMP_SPEED
		_use_stamina(JUMP_COST)

	var fov: float = weapons.current_data().zoom_fov if aiming else NORMAL_FOV
	camera.fov = lerpf(camera.fov, fov, 1.0 - exp(-15.0 * delta))
	if control:
		weapons.control(delta, camera, arm)


func _use_stamina(amount: float) -> void:
	stamina = maxf(0.0, stamina - amount)
	_rest_time = 0.0
	if stamina == 0.0:
		_exhausted = true


func _recover(delta: float) -> void:
	_rest_time += delta
	if _rest_time >= STAMINA_PAUSE:
		stamina = minf(MAX_STAMINA, stamina + STAMINA_REGAIN * delta)
	if stamina >= SPRINT_AGAIN:
		_exhausted = false


## Friedliche Bots laufen einfach im Kreis und schiessen nicht zurueck.
func _walk_dummy(delta: float) -> void:
	_dummy_time += delta
	rotation.y += 0.7 * delta
	# Ab und zu stehen bleiben, dann sind sie leichter zu treffen.
	var walking := fmod(_dummy_time, 6.0) < 4.0
	walk(Vector2(0.0, -1.0 if walking else 0.0), WALK_SPEED * 0.5, delta)


func walk(stick: Vector2, speed: float, delta: float) -> void:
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
	aiming = sync_state & 1
	sprinting = sync_state & 2
	_grounded = sync_state & 4
	weapons.knife_out = sync_state & 8


## Spart Netzwerk: vier Ja/Nein-Werte stecken in den Bits einer einzigen Zahl.
func _pack_state() -> int:
	return int(aiming) | int(sprinting) << 1 | int(_grounded) << 2 | int(weapons.knife_out) << 3


# --- Wird vom Server ausgeloest (siehe rules.gd) ---

func set_alive(value: bool) -> void:
	if value and not alive:
		weapons.reset()
		stamina = MAX_STAMINA
		_exhausted = false
		alive_since = Time.get_ticks_msec()
		if brain:
			brain.reset()
	alive = value
	_refresh()


func _refresh() -> void:
	shape.set_deferred("disabled", not alive or vehicle != null)
	_apply_camera_mode()


func teleport(pos: Vector3) -> void:
	position = pos
	sync_position = pos
	velocity = Vector3.ZERO


# --- Aussehen ---

func _apply_camera_mode() -> void:
	var inside := is_mine() and _first_person
	var shown := alive and vehicle == null
	arm.spring_length = 0.0 if inside else CAMERA_DISTANCE
	arm.position = Vector3.ZERO if inside else SHOULDER
	model.visible = shown and not inside
	arms.visible = shown and inside and not _scoped


func _animate(delta: float) -> void:
	if not alive or vehicle:
		return
	# Von aussen sieht man ihn beim Schiessen immer durchs Visier schauen.
	# In der Ich-Perspektive schiesst man aus der Huefte, bis man wirklich zielt.
	var gun_up := aiming or weapons.raised > 0.0
	var flat := Vector3(velocity.x, 0.0, velocity.z)
	figure.local_velocity = flat * basis
	figure.grounded = _grounded
	figure.sprinting = sprinting
	figure.aiming = gun_up
	figure.pitch = head.rotation.x
	figure.knife_out = weapons.knife_out
	figure.reload = weapons.reload_progress()
	figure.throwing = weapons.throw_progress()
	figure.grenade_out = weapons.is_throwing_grenade()
	figure.animate(delta)

	if is_mine():
		# Ein Zielfernrohr dicht vor dem Auge wuerde alles verdecken, dafuer gibt es _scoped.
		var near_eye := aiming and weapons.gun_kind() != "sniper" and weapons.reload_progress() < 0.0 \
				and weapons.throw_progress() < 0.0
		_aim_blend = move_toward(_aim_blend, 1.0 if near_eye else 0.0, delta * 7.0)
		var gun_high := sprinting and weapons.reload_progress() < 0.0
		_sprint_blend = move_toward(_sprint_blend, 1.0 if gun_high else 0.0, delta * 6.0)
		arms.animate(delta, flat.length(), _aim_blend, weapons.kick,
				weapons.knife_out, weapons.reload_progress(), weapons.throw_progress(), _sprint_blend,
				weapons.is_throwing_grenade())

	if _grounded and not is_dummy:
		_step_way += flat.length() * delta
		if _step_way > 2.3:
			_step_way = 0.0
			Sfx.play_at("step", global_position, -14.0)
