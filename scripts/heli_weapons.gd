class_name HeliWeapons
extends Node
## Bordwaffe (mit Ueberhitzung), Raketen und Zoom des Hubschraubers.

# Diese Werte darfst du gefahrlos aendern und ausprobieren:
const GUN := { "damage": 15, "gap": 0.1 }
const HEAT_PER_SHOT := 0.06    # 1.0 = ueberhitzt. Dauerfeuer reicht fuer etwa 3 Sekunden.
const COOLING := 0.25          # So viel Hitze verschwindet pro Sekunde.
const READY_AGAIN := 0.25      # Nach dem Ueberhitzen erst ab hier wieder schiessen.
const MAX_ROCKETS := 6
const ROCKET_GAP := 0.4
const ROCKET_RELOAD := 4.0     # Alle 4 Sekunden kommt eine Rakete nach.
const NORMAL_FOV := 75.0
const ZOOM_FOV := 28.0

var heat := 0.0
var overheated := false
var rockets := MAX_ROCKETS     # Zaehlt der Server, alle bekommen die Zahl geschickt.

var _gun_cooldown := 0.0
var _rocket_cooldown := 0.0
# Nur auf dem Server: eigene Rechnung, damit niemand die Hitze umgehen kann.
var _server_heat := 0.0
var _server_last_rocket := -10000
var _server_reload := 0.0
var _left_side := false

@onready var heli: Helicopter = get_parent()


func _physics_process(delta: float) -> void:
	heat = maxf(0.0, heat - COOLING * delta)
	if overheated and heat <= READY_AGAIN:
		overheated = false
	if multiplayer.is_server():
		_server_heat = maxf(0.0, _server_heat - COOLING * delta)
		_reload_rockets(delta)


## Wird vom Hubschrauber aufgerufen, solange der eigene Spieler ihn fliegt.
func control(delta: float, camera: Camera3D, arm: SpringArm3D) -> void:
	var fov := ZOOM_FOV if Input.is_action_pressed("aim") else NORMAL_FOV
	camera.fov = lerpf(camera.fov, fov, 1.0 - exp(-12.0 * delta))

	_gun_cooldown -= delta
	if Input.is_action_pressed("shoot") and _gun_cooldown <= 0.0 and not overheated:
		_gun_cooldown = GUN.gap
		heat += HEAT_PER_SHOT
		if heat >= 1.0:
			heat = 1.0
			overheated = true
		heli.rules.request_shot.rpc_id(1, Rules.aim_point(camera, arm, heli))

	_rocket_cooldown -= delta
	if Input.is_action_pressed("rocket") and _rocket_cooldown <= 0.0 and rockets > 0:
		_rocket_cooldown = ROCKET_GAP
		request_rocket.rpc_id(1, Rules.aim_point(camera, arm, heli))


# --- Nur Server ---

## Darf die Bordwaffe jetzt schiessen? 20 % Spielraum wegen schwankender Leitung.
func server_may_fire() -> bool:
	if _server_heat + HEAT_PER_SHOT > 1.2:
		return false
	_server_heat += HEAT_PER_SHOT
	return true


func server_refill() -> void:
	_server_heat = 0.0
	set_rockets.rpc(MAX_ROCKETS)


func _reload_rockets(delta: float) -> void:
	if rockets >= MAX_ROCKETS:
		_server_reload = 0.0
		return
	_server_reload += delta
	if _server_reload >= ROCKET_RELOAD:
		_server_reload = 0.0
		set_rockets.rpc(rockets + 1)


@rpc("any_peer", "call_local", "reliable")
func request_rocket(target: Vector3) -> void:
	if not multiplayer.is_server() or not target.is_finite():
		return
	var id := multiplayer.get_remote_sender_id()
	var now := Time.get_ticks_msec()
	if id != heli.pilot or not heli.intact or rockets <= 0 \
			or now - _server_last_rocket < ROCKET_GAP * 800.0:
		return
	_server_last_rocket = now
	_left_side = not _left_side
	var from := heli.rocket_position(_left_side)
	set_rockets.rpc(rockets - 1)
	heli.rules.launch_rocket(id, from, from.direction_to(target), heli)


@rpc("authority", "call_local", "reliable")
func set_rockets(count: int) -> void:
	rockets = count
