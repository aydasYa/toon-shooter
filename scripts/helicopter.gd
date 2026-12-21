class_name Helicopter
extends CharacterBody3D
## Einfach zu fliegender Hubschrauber. Ohne Tastendruck schwebt er von selbst.
## Der Pilot berechnet den Flug und schickt ihn an alle anderen.
## Einsteigen, Schaden und Explosion entscheidet nur der Server.

# Diese Werte darfst du gefahrlos aendern und ausprobieren:
const FLY_SPEED := 22.0
const LIFT_SPEED := 9.0
# Traegheit: niedriger = schwerer und traeger. Die Empfindlichkeit aus dem
# Pause-Menue wird mit diesen drei Werten malgenommen.
const RESPONSE := 1.3          # Beschleunigen und Bremsen
const TURN_RESPONSE := 2.5     # Wie schnell er der Maus folgt
const MAX_TURN_SPEED := 1.3    # Drehtempo in Radiant pro Sekunde (1.3 = etwa 75 Grad)
const MAX_TILT := 0.4
const MAX_HEIGHT := 55.0
const MOUSE_SPEED := 0.0022
const CRASH_SPEED := 13.0      # Ab diesem Tempo zerstoert ihn ein Aufprall.

const MAX_HP := 200
const ENTER_DISTANCE := 5.0
const REBUILD_SECONDS := 10.0

var pilot := 0                 # Spieler-Nummer des Piloten, 0 = leer.
var hp := MAX_HP
var intact := true

var _home := Vector3.ZERO
var _net_position := Vector3.ZERO
var _net_yaw := 0.0
var _net_velocity := Vector3.ZERO
var _rotor_speed := 0.0
var _cockpit_view := false
var _turn_left := 0.0          # Drehung, die er der Maus noch "schuldet".
var weapons: HeliWeapons
var _cockpit: HeliCockpit
var _model: Node3D
var _body: Node3D              # Aussenhuelle, in der Cockpit-Ansicht unsichtbar.
var _rotor: Node3D
var _tail_rotor: Node3D
var _shape: CollisionShape3D
var _pivot: Node3D
var _arm: SpringArm3D
var _camera: Camera3D

@onready var rules: Rules = $"../../Rules"


## Welchen Hubschrauber fliegt dieser Spieler gerade? (null = keinen)
static func piloted_by(tree: SceneTree, id: int) -> Helicopter:
	for heli: Helicopter in tree.get_nodes_in_group("helicopters"):
		if heli.pilot == id:
			return heli
	return null


func _ready() -> void:
	add_to_group("helicopters")
	_home = position
	_net_position = position
	_build()


func use_camera() -> void:
	_pivot.rotation.x = -0.15
	_turn_left = 0.0
	_camera.fov = HeliWeapons.NORMAL_FOV
	_apply_view()
	_camera.make_current()


func can_enter(player: Player) -> bool:
	return intact and pilot == 0 \
			and player.global_position.distance_to(global_position) < ENTER_DISTANCE


## Spitze der Bordwaffe unter der Nase.
func muzzle_position() -> Vector3:
	return global_transform * Vector3(0.0, 0.45, -2.9)


func rocket_position(left: bool) -> Vector3:
	return global_transform * Vector3(-1.25 if left else 1.25, 0.8, -1.4)


func exit_position() -> Vector3:
	return global_position + global_basis.x * 3.0 + Vector3.UP * 0.3


# --- Fliegen ---

## Der Pilot steuert. Ist niemand drin, kuemmert sich der Server um das Absinken.
func _is_controller() -> bool:
	return multiplayer.get_unique_id() == (pilot if pilot != 0 else 1)


func _is_own_flight() -> bool:
	return pilot != 0 and pilot == multiplayer.get_unique_id()


func _unhandled_input(event: InputEvent) -> void:
	if not _is_own_flight() or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		# Beim Zoomen langsamer, sonst waere das Zielen zu zappelig.
		var speed := MOUSE_SPEED * Settings.heli_sensitivity * _camera.fov / HeliWeapons.NORMAL_FOV
		# Nicht sofort drehen, sondern vormerken. _steer() holt es traege nach.
		_turn_left = clampf(_turn_left - event.relative.x * speed, -1.0, 1.0)
		var up_down: float = event.relative.y * speed * (1.0 if Settings.invert_heli else -1.0)
		_pivot.rotation.x = clampf(_pivot.rotation.x + up_down, -1.2, 0.6)
	elif event.is_action_pressed("camera"):
		_cockpit_view = not _cockpit_view
		_apply_view()
	else:
		weapons.handle_event(event)


func _physics_process(delta: float) -> void:
	if intact:
		if _is_controller():
			_fly(delta)
		else:
			_follow_network(delta)
	_animate(delta)


func _fly(delta: float) -> void:
	var wish := Vector3(0.0, -6.0, 0.0)   # Leer: langsam zu Boden sinken.
	if pilot != 0:
		wish = Vector3.ZERO
		_steer(delta)
		if Net.test_mode or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			weapons.control(delta, _camera, _arm)
			var stick := Input.get_vector("left", "right", "forward", "back")
			wish = basis * Vector3(stick.x, 0.0, stick.y) * FLY_SPEED
			wish.y = Input.get_axis("down", "jump") * LIFT_SPEED
	var response := RESPONSE * (Settings.heli_sensitivity if pilot != 0 else 1.0)
	velocity = velocity.lerp(wish, 1.0 - exp(-response * delta))

	var before := velocity
	move_and_slide()
	# Wie viel Tempo hat der Aufprall geschluckt?
	if pilot != 0 and get_slide_collision_count() > 0 \
			and before.distance_to(velocity) > CRASH_SPEED:
		report_crash.rpc_id(1)

	# Nicht aus der Karte fliegen.
	var limit := World.SIZE / 2.0 - 4.0
	position.x = clampf(position.x, -limit, limit)
	position.z = clampf(position.z, -limit, limit)
	position.y = minf(position.y, MAX_HEIGHT)

	_net_position = position
	_net_yaw = rotation.y
	_net_velocity = velocity
	if Engine.get_physics_frames() % 2 == 0:
		_receive_flight.rpc(position, rotation.y, velocity)


## Dreht den Hubschrauber traege in die Richtung, die die Maus vorgibt.
func _steer(delta: float) -> void:
	var sensitivity := Settings.heli_sensitivity
	var turn := _turn_left * (1.0 - exp(-TURN_RESPONSE * sensitivity * delta))
	var limit := MAX_TURN_SPEED * sensitivity * delta
	turn = clampf(turn, -limit, limit)
	_turn_left -= turn
	rotation.y += turn


func _follow_network(delta: float) -> void:
	var weight := 1.0 - exp(-15.0 * delta)
	# Zwischen zwei Nachrichten schaetzen wir, wo er weiterfliegt.
	_net_position += _net_velocity * delta
	position = position.lerp(_net_position, weight)
	rotation.y = lerp_angle(rotation.y, _net_yaw, weight)
	velocity = _net_velocity


@rpc("any_peer", "unreliable_ordered")
func _receive_flight(pos: Vector3, yaw: float, speed: Vector3) -> void:
	# Nur Daten vom echten Piloten (oder vom Server, wenn leer) annehmen.
	var sender := multiplayer.get_remote_sender_id()
	if sender != (pilot if pilot != 0 else 1):
		return
	if not (pos.is_finite() and is_finite(yaw) and speed.is_finite()):
		return
	_net_position = pos
	_net_yaw = yaw
	_net_velocity = speed


# --- Bitten der Clients, der Server prueft sie ---

@rpc("any_peer", "call_local", "reliable")
func request_enter() -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	var player := rules.get_player(id)
	if player and player.alive and piloted_by(get_tree(), id) == null and can_enter(player):
		_set_state.rpc(id, hp, true)


@rpc("any_peer", "call_local", "reliable")
func request_exit() -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() == pilot and pilot != 0:
		_set_state.rpc(0, hp, true)


@rpc("any_peer", "call_local", "reliable")
func report_crash() -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() == pilot and pilot != 0:
		_explode(0)


# --- Nur Server ---

func take_damage(damage: int, shooter_id: int) -> void:
	if not intact:
		return
	hp = maxi(0, hp - damage)
	if hp == 0:
		_explode(shooter_id)
	else:
		_set_state.rpc(pilot, hp, true)


func pilot_left(id: int) -> void:
	if pilot == id:
		_set_state.rpc(0, hp, intact)


func send_state_to(id: int) -> void:
	_set_state.rpc_id(id, pilot, hp, intact)
	weapons.set_rockets.rpc_id(id, weapons.rockets)


func _explode(winner_id: int) -> void:
	var loser := pilot
	_set_state.rpc(0, 0, false)
	if loser != 0:
		rules.eliminate(loser, winner_id)
	get_tree().create_timer(REBUILD_SECONDS).timeout.connect(
			func() -> void:
				_set_state.rpc(0, MAX_HP, true)
				weapons.server_refill())


@rpc("authority", "call_local", "reliable")
func _set_state(new_pilot: int, new_hp: int, new_intact: bool) -> void:
	if intact and not new_intact:
		Toon.explosion(get_parent(), position + Vector3.UP, 5.0)
		Sfx.play_at("explosion", global_position, 6.0)
	elif new_intact and not intact:
		position = _home
		rotation = Vector3.ZERO
		velocity = Vector3.ZERO
		_net_position = _home
		_net_yaw = 0.0
		_net_velocity = Vector3.ZERO
	pilot = new_pilot
	hp = new_hp
	intact = new_intact
	visible = intact
	_shape.set_deferred("disabled", not intact)
	_apply_view()


# --- Aussehen ---

func _animate(delta: float) -> void:
	_rotor_speed = move_toward(_rotor_speed, 28.0 if pilot != 0 else 0.0, 14.0 * delta)
	_rotor.rotate_y(_rotor_speed * delta)
	_tail_rotor.rotate_x(_rotor_speed * delta)
	# Die Neigung ist nur Optik: Er lehnt sich in die Flugrichtung.
	var local := velocity * basis
	var weight := 1.0 - exp(-6.0 * delta)
	_model.rotation.x = lerpf(_model.rotation.x, local.z / FLY_SPEED * MAX_TILT, weight)
	_model.rotation.z = lerpf(_model.rotation.z, -local.x / FLY_SPEED * MAX_TILT, weight)


func _apply_view() -> void:
	var inside := _cockpit_view and _is_own_flight()
	_cockpit.visible = inside
	_body.visible = not inside
	# Von aussen sitzt der Drehpunkt ueber den Rotoren, damit sie das Fadenkreuz nicht verdecken.
	_arm.spring_length = 0.0 if inside else 12.0
	_pivot.position = HeliCockpit.EYE if inside else Vector3(0.0, 5.5, 0.0)

func _build() -> void:
	_shape = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.0, 2.2, 5.0)
	_shape.shape = box
	_shape.position.y = 1.1
	add_child(_shape)

	_model = Node3D.new()
	add_child(_model)
	_body = Node3D.new()
	_model.add_child(_body)
	var paint := Color("6f8a4b")
	var dark := Color("2d3138")
	Toon.box(_body, Vector3(1.8, 1.5, 3.0), Vector3(0, 1.25, 0), paint)
	Toon.box(_body, Vector3(1.6, 1.0, 1.0), Vector3(0, 1.1, -1.9), Color("8fd3ec"))
	Toon.box(_body, Vector3(0.45, 0.45, 3.4), Vector3(0, 1.5, 3.1), paint)
	Toon.box(_body, Vector3(0.15, 1.3, 0.7), Vector3(0, 2.1, 4.6), Color("e8b52e"))
	Toon.box(_body, Vector3(0.25, 0.4, 0.25), Vector3(0, 2.2, 0), dark)
	for side: float in [-1.0, 1.0]:
		Toon.box(_body, Vector3(0.14, 0.14, 3.4), Vector3(0.9 * side, 0.08, -0.2), dark)
		Toon.box(_body, Vector3(0.1, 0.5, 0.1), Vector3(0.8 * side, 0.33, 0.7), dark)
		Toon.box(_body, Vector3(0.1, 0.5, 0.1), Vector3(0.8 * side, 0.33, -0.9), dark)

	# Minigun unter der Nase: sechs Laeufe im Kreis
	Toon.sphere(_body, 0.25, Vector3(0, 0.5, -1.9), dark, 0.02)
	for i in 6:
		var around := Vector3(0.07, 0, 0).rotated(Vector3.BACK, TAU * i / 6.0)
		Toon.tube(_body, 0.03, 0.9, Vector3(0, 0.45, -2.4) + around, Color("4b525b"), 0.012)
	Toon.tube(_body, 0.12, 0.08, Vector3(0, 0.45, -2.6), dark, 0.012)

	# Raketenwerfer links und rechts
	for side: float in [-1.0, 1.0]:
		Toon.box(_body, Vector3(0.5, 0.1, 0.5), Vector3(1.05 * side, 1.0, -0.4), dark)
		Toon.box(_body, Vector3(0.45, 0.45, 1.3), Vector3(1.25 * side, 0.8, -0.5), Color("55652f"))
		for hole: float in [-0.1, 0.1]:
			Toon.sphere(_body, 0.09, Vector3(1.25 * side + hole, 0.8, -1.15), Color("d9472f"), 0.0)

	_rotor = Node3D.new()
	_rotor.position = Vector3(0, 2.45, 0)
	_model.add_child(_rotor)
	Toon.box(_rotor, Vector3(7.0, 0.06, 0.3), Vector3.ZERO, dark, 0.0)
	Toon.box(_rotor, Vector3(0.3, 0.06, 7.0), Vector3.ZERO, dark, 0.0)
	_tail_rotor = Node3D.new()
	_tail_rotor.position = Vector3(0.2, 2.2, 4.7)
	_model.add_child(_tail_rotor)
	Toon.box(_tail_rotor, Vector3(0.05, 1.5, 0.14), Vector3.ZERO, dark, 0.0)

	_pivot = Node3D.new()
	add_child(_pivot)
	_arm = SpringArm3D.new()
	_arm.add_excluded_object(get_rid())
	_pivot.add_child(_arm)
	_camera = Camera3D.new()
	_arm.add_child(_camera)

	_cockpit = HeliCockpit.new()
	add_child(_cockpit)
	weapons = HeliWeapons.new()
	weapons.name = "Weapons"   # Fester Name, damit das Netzwerk ihn findet.
	add_child(weapons)
	_apply_view()
