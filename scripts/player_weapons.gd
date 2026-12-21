class_name PlayerWeapons
extends Node
## Waffen eines Spielers: schiessen, nachladen, wechseln, Messer und Granaten werfen.
## Der eigene PC reagiert sofort, der Server zaehlt aber selbst mit und lehnt
## Schuesse ab, die nicht erlaubt sind (zu schnell, Magazin leer, noch am Nachladen).

const SWITCH_SECONDS := 0.35
const SPRINT_OUT_SECONDS := 0.2 # So lange dauert es, die Waffe nach dem Sprint herunterzunehmen.
const THROW_SECONDS := 0.6
const THROW_RELEASE := 0.4        # Nach 40 % der Bewegung verlaesst das Messer die Hand.
const RAISED_SECONDS := 0.9       # So lange bleibt die Waffe nach einem Schuss oben.
const MAX_GRENADES := 2           # Anzahl der Wuerfe. Jeder Wurf sind drei Granaten.
const GRENADE_RELOAD := 8.0       # Alle 8 Sekunden kommt ein Wurf zurueck.

var ammo := Weapons.MAGAZINE
var knife_out := false
var raised := 0.0                 # Groesser 0 = Waffe wird hochgehalten.
var kick := 0.0                   # Rueckstoss fuer die Anzeige, 1 bis 0
var grenades := MAX_GRENADES

var _reload_left := 0.0
var _throw_left := 0.0
var _throw_sent := true
var _throw_grenade := false       # Fliegen beim aktuellen Wurf Granaten oder das Messer?
var _cooldown := 0.0
# Nur auf dem Server:
var _server_ammo := Weapons.MAGAZINE
var _server_ready_at := 0
var _server_last_shot := -10000
var _server_last_throw := -10000
var _server_grenades := MAX_GRENADES
var _grenade_time := 0.0

@onready var player: Player = get_parent()


func gun_data() -> Dictionary:
	return Weapons.DATA[gun_kind()]


func gun_kind() -> String:
	return Classes.LIST[player.class_id].weapon


func current_data() -> Dictionary:
	return Weapons.DATA["knife"] if knife_out else gun_data()


## 0 bis 1 waehrend des Nachladens, sonst -1.
func reload_progress() -> float:
	return 1.0 - _reload_left / gun_data().reload if _reload_left > 0.0 else -1.0


func throw_progress() -> float:
	return 1.0 - _throw_left / THROW_SECONDS if _throw_left > 0.0 else -1.0


func is_throwing_grenade() -> bool:
	return _throw_grenade and _throw_left > 0.0


## Nach dem Wiedereinstieg ist alles wieder voll.
func reset() -> void:
	ammo = Weapons.MAGAZINE
	_server_ammo = Weapons.MAGAZINE
	_server_ready_at = 0
	_reload_left = 0.0
	_throw_left = 0.0
	_throw_sent = true
	grenades = MAX_GRENADES
	_server_grenades = MAX_GRENADES
	_grenade_time = 0.0
	raised = 0.0


func _physics_process(delta: float) -> void:
	raised -= delta
	kick = move_toward(kick, 0.0, delta * 9.0)
	_throw_left -= delta
	if multiplayer.is_server():
		_refill_grenades(delta)
	if _reload_left > 0.0:
		_reload_left -= delta
		if _reload_left <= 0.0:
			ammo = Weapons.MAGAZINE
			Sfx.play_at("magazine_in", player.global_position + Vector3.UP, -8.0)


# --- Eigener Spieler ---

func handle_event(event: InputEvent) -> void:
	if event.is_action_pressed("reload"):
		start_reload()
	elif event.is_action_pressed("switch"):
		select_knife(not knife_out)
	elif event.is_action_pressed("grenade"):
		throw_grenades()
	elif event.is_action_pressed("weapon_1"):
		select_knife(false)
	elif event.is_action_pressed("weapon_2"):
		select_knife(true)


func select_knife(value: bool) -> void:
	if value == knife_out or _throw_left > 0.0:
		return
	knife_out = value
	_reload_left = 0.0   # Wechseln bricht das Nachladen ab.
	_cooldown = SWITCH_SECONDS


## Granaten gehen immer sofort, ohne vorher die Waffe zu wechseln.
func throw_grenades() -> void:
	if grenades <= 0 or _throw_left > 0.0:
		return
	grenades -= 1
	_reload_left = 0.0   # Werfen bricht das Nachladen ab.
	_cooldown = THROW_SECONDS
	_start_throw(true)


func _start_throw(grenade: bool) -> void:
	_throw_grenade = grenade
	_throw_left = THROW_SECONDS
	_throw_sent = false
	raised = RAISED_SECONDS


func start_reload() -> void:
	if knife_out or _reload_left > 0.0 or _throw_left > 0.0 or ammo >= Weapons.MAGAZINE:
		return
	_begin_reload()
	request_reload.rpc_id(1)


func control(delta: float, camera: Camera3D, arm: SpringArm3D) -> void:
	_cooldown -= delta
	if player.sprinting:
		_cooldown = maxf(_cooldown, SPRINT_OUT_SECONDS)
	if _throw_left <= 0.0:
		_throw_sent = true   # Wurf wurde unterbrochen, zum Beispiel durch Einsteigen.
	if not _throw_sent and _throw_left <= THROW_SECONDS * (1.0 - THROW_RELEASE):
		_throw_sent = true
		player.ui.pulse_crosshair()
		Sfx.play_at("throw", player.eye_position())
		var target := Rules.aim_point(camera, arm, player)
		if _throw_grenade:
			request_grenades.rpc_id(1, target)
		else:
			request_throw.rpc_id(1, target)
	if not Input.is_action_pressed("shoot") or _cooldown > 0.0:
		return
	if knife_out:
		_cooldown = Weapons.DATA["knife"].gap
		_start_throw(false)
	elif _reload_left > 0.0:
		return
	elif ammo <= 0:
		start_reload()
	else:
		_cooldown = gun_data().gap
		ammo -= 1
		show_shot()
		player.ui.pulse_crosshair()
		request_shot.rpc_id(1, Rules.aim_point(camera, arm, player))
		if ammo == 0:
			start_reload()


## Rueckstoss, Knall und Waffe hochnehmen.
func show_shot() -> void:
	kick = 1.0
	raised = RAISED_SECONDS
	player.figure.kick()
	Sfx.play_at(gun_kind(), player.muzzle_position())


func _begin_reload() -> void:
	_reload_left = gun_data().reload
	Sfx.play_at("magazine_out", player.global_position + Vector3.UP, -8.0)


# --- Bitten an den Server ---

func _sender_is_owner() -> bool:
	return multiplayer.is_server() and multiplayer.get_remote_sender_id() == player.name.to_int() \
			and player.alive and player.vehicle == null


@rpc("any_peer", "call_local", "reliable")
func request_shot(target: Vector3) -> void:
	if not _sender_is_owner() or not target.is_finite():
		return
	var now := Time.get_ticks_msec()
	# 20 % Spielraum, weil Nachrichten im Netz mal schneller, mal langsamer ankommen.
	if _server_ammo <= 0 or now < _server_ready_at \
			or now - _server_last_shot < gun_data().gap * 800.0:
		return
	_server_last_shot = now
	_server_ammo -= 1
	var from := player.eye_position()
	player.rules.launch(gun_kind(), player.name.to_int(), from, from.direction_to(target))


@rpc("any_peer", "call_local", "reliable")
func request_throw(target: Vector3) -> void:
	if not _sender_is_owner() or not target.is_finite():
		return
	var now := Time.get_ticks_msec()
	if now - _server_last_throw < Weapons.DATA["knife"].gap * 800.0:
		return
	_server_last_throw = now
	var from := player.eye_position()
	player.rules.launch("knife", player.name.to_int(), from, from.direction_to(target))


@rpc("any_peer", "call_local", "reliable")
func request_grenades(target: Vector3) -> void:
	if not _sender_is_owner() or not target.is_finite():
		return
	var now := Time.get_ticks_msec()
	if _server_grenades > 0 and now - _server_last_throw >= THROW_SECONDS * 800.0:
		_server_last_throw = now
		_server_grenades -= 1
		var from := player.eye_position()
		for direction in Weapons.grenade_throw(from, target):
			player.rules.launch("grenade", player.name.to_int(), from, direction)
	_set_grenades.rpc_id(player.name.to_int(), _server_grenades)


func _refill_grenades(delta: float) -> void:
	if _server_grenades >= MAX_GRENADES:
		_grenade_time = 0.0
		return
	_grenade_time += delta
	if _grenade_time >= GRENADE_RELOAD:
		_grenade_time = 0.0
		_server_grenades += 1
		_set_grenades.rpc_id(player.name.to_int(), _server_grenades)


@rpc("any_peer", "call_local", "reliable")
func request_reload() -> void:
	if not _sender_is_owner():
		return
	_server_ammo = Weapons.MAGAZINE
	_server_ready_at = Time.get_ticks_msec() + int(gun_data().reload * 800.0)
	_show_reload.rpc()


## Nur Server: Ein Bot schiesst. Fuer ihn gelten dieselben Regeln: Tempo, Magazin, Nachladen.
## "error" ist sein Zielfehler in Grad. Gibt true zurueck, wenn ein Schuss raus ist.
func bot_shoot(target: Vector3, error: float) -> bool:
	var now := Time.get_ticks_msec()
	var data := gun_data()
	if now < _server_ready_at or now - _server_last_shot < data.gap * 1000.0:
		return false
	if _server_ammo <= 0:
		_server_ammo = Weapons.MAGAZINE
		_server_ready_at = now + int(data.reload * 1000.0)
		_show_reload.rpc()
		return false
	_server_last_shot = now
	_server_ammo -= 1
	var from := player.eye_position()
	var seconds: float = from.distance_to(target) / data.speed
	target.y += 0.5 * data.gravity * seconds * seconds   # Bullet Drop ausgleichen
	var direction := BotBrain.shaky(from.direction_to(target), error)
	player.rules.launch(gun_kind(), player.name.to_int(), from, direction)
	return true


# --- Vom Server an alle, damit man es auch bei den anderen sieht ---

@rpc("authority", "call_local", "reliable")
func _show_reload() -> void:
	if not player.is_mine():
		_begin_reload()


## Der Server zaehlt die Granaten und sagt dem Besitzer, wie viele Wuerfe uebrig sind.
@rpc("authority", "call_local", "reliable")
func _set_grenades(count: int) -> void:
	grenades = count


## Ein anderer Spieler hat geschossen oder geworfen.
func show_remote_shot(kind: String) -> void:
	if kind == "knife" or kind == "grenade":
		if kind == "grenade" and is_throwing_grenade():
			return   # Drei Granaten, aber nur eine Wurfbewegung.
		_throw_grenade = kind == "grenade"
		_throw_left = THROW_SECONDS * (1.0 - THROW_RELEASE)
		raised = RAISED_SECONDS
		Sfx.play_at("throw", player.eye_position())
	else:
		show_shot()
