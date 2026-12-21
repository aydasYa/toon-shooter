class_name HeliWeapons
extends Node
## Waffen des Hubschraubers: Minigun (kann ueberhitzen) ODER Raketen, dazu der Zoom.
## Man muss umschalten, beides gleichzeitig geht nicht. Schaden und Tempo: weapons.gd.

# Diese Werte darfst du gefahrlos aendern und ausprobieren:
const HEAT_PER_SHOT := 0.06    # 1.0 = ueberhitzt. Dauerfeuer reicht fuer etwa 3 Sekunden.
const COOLING := 0.25          # So viel Hitze verschwindet pro Sekunde.
const READY_AGAIN := 0.25      # Nach dem Ueberhitzen erst ab hier wieder schiessen.
const MAX_ROCKETS := 6
const ROCKET_RELOAD := 4.0     # Alle 4 Sekunden kommt eine Rakete nach.
const SWITCH_SECONDS := 0.5    # So lange dauert das Umschalten.
const NORMAL_FOV := 75.0
const ZOOM_FOV := 28.0

var rockets_selected := false
var heat := 0.0
var overheated := false
var rockets := MAX_ROCKETS     # Zaehlt der Server, alle bekommen die Zahl geschickt.

var _cooldown := 0.0
# Nur auf dem Server: eigene Rechnung, damit niemand die Regeln umgehen kann.
var _server_heat := 0.0
var _server_last_gun := -10000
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


## Streuung der gewaehlten Waffe in Grad.
func spread() -> float:
	return 0.0 if rockets_selected else Weapons.DATA["minigun"].spread


# --- Eigener Pilot ---

func handle_event(event: InputEvent) -> void:
	if event.is_action_pressed("switch"):
		select_rockets(not rockets_selected)
	elif event.is_action_pressed("weapon_1"):
		select_rockets(false)
	elif event.is_action_pressed("weapon_2"):
		select_rockets(true)


func select_rockets(value: bool) -> void:
	if value == rockets_selected:
		return
	rockets_selected = value
	_cooldown = SWITCH_SECONDS
	Sfx.play("magazine_out", -8.0)


## Wird vom Hubschrauber aufgerufen, solange der eigene Spieler ihn fliegt.
func control(delta: float, camera: Camera3D) -> void:
	var fov := ZOOM_FOV if Input.is_action_pressed("aim") else NORMAL_FOV
	camera.fov = lerpf(camera.fov, fov, 1.0 - exp(-12.0 * delta))

	_cooldown -= delta
	if not Input.is_action_pressed("shoot") or _cooldown > 0.0:
		return
	if rockets_selected:
		if rockets > 0:
			_cooldown = Weapons.DATA["rocket"].gap
			request_rocket.rpc_id(1, heli.gun_target())
	elif not overheated:
		_cooldown = Weapons.DATA["minigun"].gap
		heat += HEAT_PER_SHOT
		if heat >= 1.0:
			heat = 1.0
			overheated = true
		Sfx.play_at("minigun", heli.muzzle_position())
		request_gun.rpc_id(1, heli.gun_target())


# --- Nur Server ---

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


func _sender_is_pilot() -> bool:
	return multiplayer.is_server() and heli.intact and heli.pilot != 0 \
			and multiplayer.get_remote_sender_id() == heli.pilot


## Ist seit "last" genug Zeit vergangen? 20 % Spielraum wegen schwankender Leitung.
func _passed(last: int, seconds: float) -> bool:
	return Time.get_ticks_msec() - last >= seconds * 800.0


@rpc("any_peer", "call_local", "reliable")
func request_gun(target: Vector3) -> void:
	if not _sender_is_pilot() or not target.is_finite():
		return
	# Kurz nach einer Rakete ist die Minigun gesperrt, sonst koennte man beides mischen.
	if not _passed(_server_last_gun, Weapons.DATA["minigun"].gap) \
			or not _passed(_server_last_rocket, SWITCH_SECONDS) \
			or _server_heat + HEAT_PER_SHOT > 1.2:
		return
	_server_last_gun = Time.get_ticks_msec()
	_server_heat += HEAT_PER_SHOT
	var from := heli.muzzle_position()
	# Kugeln fallen unterwegs. Darum ein wenig hoeher zielen, damit sie im Ring ankommen.
	var seconds: float = from.distance_to(target) / Weapons.DATA["minigun"].speed
	target.y += 0.5 * Weapons.DATA["minigun"].gravity * seconds * seconds
	var direction := Weapons.scatter(from.direction_to(target), Weapons.DATA["minigun"].spread)
	heli.rules.launch("minigun", heli.pilot, from, direction)


@rpc("any_peer", "call_local", "reliable")
func request_rocket(target: Vector3) -> void:
	if not _sender_is_pilot() or not target.is_finite() or rockets <= 0:
		return
	if not _passed(_server_last_rocket, Weapons.DATA["rocket"].gap) \
			or not _passed(_server_last_gun, SWITCH_SECONDS):
		return
	_server_last_rocket = Time.get_ticks_msec()
	_left_side = not _left_side
	var from := heli.rocket_position(_left_side)
	set_rockets.rpc(rockets - 1)
	heli.rules.launch("rocket", heli.pilot, from, from.direction_to(target))


@rpc("authority", "call_local", "reliable")
func set_rockets(count: int) -> void:
	rockets = count
