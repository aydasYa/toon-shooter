class_name Helicopter
extends CharacterBody3D
## Hubschrauber: Einsteigen, Netzwerk, Schaden. Der Pilot berechnet den Flug und
## schickt ihn an alle anderen. Schaden und Explosion entscheidet nur der Server.
##
## Die Teile (scenes/helicopter.tscn):
##   Flight  = Flugphysik (heli_flight.gd), Werte im Inspector aenderbar
##   Visual  = Modell und Comic-Bewegungen (heli_visual.gd)
##   Camera  = Kamera (heli_camera.gd)
##   Cockpit = Innenansicht, Weapons = Minigun und Raketen

const MAX_HEIGHT := 55.0
const CRASH_SPEED := 13.0      # Ab diesem Tempo zerstoert ihn ein Aufprall.
const SOFT_LANDING := 1.5      # Schneller als das? Dann federt er einmal nach.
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
var _net_tilt := Vector2.ZERO
var _was_on_floor := true
var _turn_rate := 0.0          # Gemessenes Drehtempo, auch bei fremden Piloten bekannt.

@onready var flight: HeliFlight = $Flight
@onready var visual: HeliVisual = $Visual
@onready var rig: HeliCamera = $Camera
@onready var cockpit: HeliCockpit = $Cockpit
@onready var weapons: HeliWeapons = $Weapons
@onready var rules: Rules = $"../../Rules"
@onready var _shape: CollisionShape3D = $Shape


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
	apply_view()


## Neuer Stammplatz, wenn die Karte wechselt.
func move_home(place: Vector3) -> void:
	_home = place
	_net_position = place
	position = place


func use_camera() -> void:
	flight.settle(rotation.y, -0.15)
	rig.start()
	apply_view()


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


## In diese Richtung zeigt die Waffe WIRKLICH. Sie zieht der Maus traege nach.
func gun_direction() -> Vector3:
	return Basis.from_euler(Vector3(flight.gun_pitch, rotation.y, 0.0)) * Vector3.FORWARD


## Der Punkt in der Welt, auf dem der Ring des Fadenkreuzes liegt. Genau dorthin fliegt der Schuss.
func gun_target() -> Vector3:
	return Rules.aim_along(rig.camera.global_position, gun_direction(), rig.arm.get_hit_length(), self)


# --- Fliegen ---

## Der Pilot steuert. Ist niemand drin, kuemmert sich der Server um das Absinken.
func _is_controller() -> bool:
	return multiplayer.get_unique_id() == (pilot if pilot != 0 else 1)


func is_own_flight() -> bool:
	return pilot != 0 and pilot == multiplayer.get_unique_id()


func _unhandled_input(event: InputEvent) -> void:
	if not is_own_flight() or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		rig.look(event.relative)
	elif event.is_action_pressed("camera"):
		rig.set_inside(not rig.inside)
		apply_view()
	else:
		weapons.handle_event(event)


func _physics_process(delta: float) -> void:
	if not intact:
		return
	var old_yaw := rotation.y
	if _is_controller():
		_fly(delta)
	else:
		_follow_network(delta)
	_turn_rate = clampf(angle_difference(old_yaw, rotation.y) / delta, -4.0, 4.0)


## Nur Optik. Die Physik rechnet 60-mal pro Sekunde, der Monitor zeigt oft mehr Bilder.
func _process(delta: float) -> void:
	if not intact:
		return
	var ahead := smooth_offset()
	var tilt := flight.tilt if _is_controller() else _net_tilt
	visual.animate(delta, velocity, _turn_rate, tilt, flight.rotor_power, _was_on_floor, ahead)
	cockpit.transform = ahead


## Kleines Stueck, das er seit dem letzten Physik-Schritt schon weitergeflogen ist.
## Ohne das wuerde er auf schnellen Monitoren leicht ruckeln.
func smooth_offset() -> Transform3D:
	var seconds := Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second
	return Transform3D(Basis(Vector3.UP, _turn_rate * seconds),
			velocity.rotated(Vector3.UP, -rotation.y) * seconds)


func smooth_transform() -> Transform3D:
	return global_transform * smooth_offset()


func _fly(delta: float) -> void:
	_read_input(delta)
	rotation.y = flight.next_yaw(delta, rotation.y)
	velocity = flight.next_velocity(delta, velocity, rotation.y, is_on_floor())

	var before := velocity
	move_and_slide()
	_check_impact(before)

	# Nicht aus der Karte fliegen.
	var limit := rules.world.map.size / 2.0 - 4.0
	position.x = clampf(position.x, -limit, limit)
	position.z = clampf(position.z, -limit, limit)
	if position.y > MAX_HEIGHT:
		position.y = MAX_HEIGHT
		velocity.y = minf(velocity.y, 0.0)

	if is_own_flight() and _has_control():
		weapons.control(delta, rig.camera)

	_net_position = position
	_net_yaw = rotation.y
	_net_velocity = velocity
	_net_tilt = flight.tilt
	if Engine.get_physics_frames() % 2 == 0:
		_receive_flight.rpc(position, rotation.y, velocity, flight.tilt)


func _has_control() -> bool:
	return Net.test_mode or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


## Uebersetzt Tasten und Maus in Eingaben fuer die Flugphysik.
func _read_input(delta: float) -> void:
	flight.engine_on = pilot != 0
	flight.stick = Vector2.ZERO
	flight.lift_input = 0.0
	flight.brake = false
	flight.sensitivity = Settings.heli_sensitivity if pilot != 0 else 1.0
	if pilot == 0:
		flight.aim_yaw = rotation.y
		return
	if _has_control():
		flight.stick = Input.get_vector("left", "right", "forward", "back")
		flight.lift_input = Input.get_axis("down", "jump")
		flight.brake = Input.is_action_pressed("brake")
		rig.turn(Input.get_axis("yaw_right", "yaw_left") * 1.6 * delta)
	flight.aim_yaw = rig.yaw
	flight.aim_pitch = rig.pitch


## Aufprall: zu schnell = Absturz, sonst eine kleine Federung beim Landen.
func _check_impact(before: Vector3) -> void:
	if pilot != 0 and get_slide_collision_count() > 0 \
			and before.distance_to(velocity) > CRASH_SPEED:
		report_crash.rpc_id(1)
	if is_on_floor() and before.y < -SOFT_LANDING:
		velocity.y = -before.y * flight.landing_bounce_strength
		visual.land(-before.y)
	_was_on_floor = is_on_floor()


func _follow_network(delta: float) -> void:
	flight.rotor_power = move_toward(flight.rotor_power, 1.0 if pilot != 0 else 0.0,
			delta / flight.rotor_spool_seconds)
	var weight := 1.0 - exp(-15.0 * delta)
	# Zwischen zwei Nachrichten schaetzen wir, wo er weiterfliegt.
	_net_position += _net_velocity * delta
	position = position.lerp(_net_position, weight)
	rotation.y = lerp_angle(rotation.y, _net_yaw, weight)
	velocity = _net_velocity
	_was_on_floor = velocity.length() < 0.1 and pilot == 0


@rpc("any_peer", "unreliable_ordered")
func _receive_flight(pos: Vector3, yaw: float, speed: Vector3, tilt: Vector2) -> void:
	# Nur Daten vom echten Piloten (oder vom Server, wenn leer) annehmen.
	var sender := multiplayer.get_remote_sender_id()
	if sender != (pilot if pilot != 0 else 1):
		return
	if not (pos.is_finite() and is_finite(yaw) and speed.is_finite() and tilt.is_finite()):
		return
	_net_position = pos
	_net_yaw = yaw
	_net_velocity = speed
	_net_tilt = tilt.limit_length(1.0)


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
		flight.reset()
		_net_position = _home
		_net_yaw = 0.0
		_net_velocity = Vector3.ZERO
		_net_tilt = Vector2.ZERO
	pilot = new_pilot
	hp = new_hp
	intact = new_intact
	visible = intact
	_shape.set_deferred("disabled", not intact)
	apply_view()


## Cockpit oder Aussenhuelle zeigen. Das Cockpit sieht nur der eigene Pilot.
func apply_view() -> void:
	var inside := rig.in_cockpit() and is_own_flight()
	cockpit.visible = inside
	visual.body.visible = not inside
