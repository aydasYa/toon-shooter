class_name Rules
extends Node
## Spielregeln: Leben, Treffer, Punkte, Wiedereinstieg.
## Wichtig: Entscheiden darf hier nur der Server. Clients duerfen nur bitten.
## @rpc markiert Funktionen, die ein PC auf einem anderen PC ausloesen kann.

signal stats_changed
signal eliminated(winner: String, loser: String)
signal hit_confirmed

const HEAD_HEIGHT := 1.45
const HEAD_FACTOR := 2
const SHOT_RANGE := 150.0
const RESPAWN_SECONDS := 3.0
const ROCKET_RADIUS := 5.0
const ROCKET_MAX_DAMAGE := 110.0   # in der Mitte der Explosion
const ROCKET_MIN_DAMAGE := 25.0    # am Rand
const DUMMY_COUNT := 3   # Uebungsgegner, damit man auch allein testen kann.

## Pro Spieler-Nummer: { name, class_id, team, hp, points, outs }
## Uebungsgegner haben negative Nummern: -1, -2, -3.
var stats := {}
var _last_shot := {}
var _rockets := {}
var _next_rocket := 1

@onready var players: Node3D = $"../Players"
@onready var spawner: MultiplayerSpawner = $"../PlayerSpawner"
@onready var world: World = $"../World"


func get_player(id: int) -> Player:
	return players.get_node_or_null(str(id)) as Player


# --- Beitreten und verlassen (nur Server) ---

@rpc("any_peer", "reliable")
func register(player_name: String, class_id: int) -> void:
	if multiplayer.is_server():
		add_player(multiplayer.get_remote_sender_id(), player_name, class_id)


func add_player(id: int, player_name: String, class_id: int) -> void:
	if stats.has(id):
		return
	var clean_name := player_name.strip_edges().left(16)
	if clean_name.is_empty():
		clean_name = "Player"
	_add(id, clean_name, clampi(class_id, 0, Classes.LIST.size() - 1), _smaller_team())
	if id != 1:
		for heli: Helicopter in get_tree().get_nodes_in_group("helicopters"):
			heli.send_state_to(id)


func add_dummies() -> void:
	for i in DUMMY_COUNT:
		_add(-1 - i, "Dummy %d" % (i + 1), i % Classes.LIST.size(), Classes.NO_TEAM)


func _add(id: int, player_name: String, class_id: int, team: int) -> void:
	stats[id] = {
		"name": player_name, "class_id": class_id, "team": team,
		"hp": Classes.LIST[class_id].hp, "points": 0, "outs": 0,
	}
	spawner.spawn({
		"id": id, "position": world.random_spawn(team), "class_id": class_id, "team": team,
	})
	_send_stats.rpc(stats)


func remove_player(id: int) -> void:
	stats.erase(id)
	_last_shot.erase(id)
	for heli: Helicopter in get_tree().get_nodes_in_group("helicopters"):
		heli.pilot_left(id)
	var player := get_player(id)
	if player:
		player.queue_free()
	_send_stats.rpc(stats)


func _smaller_team() -> int:
	var balance := 0
	for entry: Dictionary in stats.values():
		if entry.team == Classes.BLUE:
			balance += 1
		elif entry.team == Classes.RED:
			balance -= 1
	return Classes.RED if balance > 0 else Classes.BLUE


# --- Schiessen ---

## Welcher Punkt der Welt liegt genau unter dem Fadenkreuz?
static func aim_point(camera: Camera3D, arm: SpringArm3D, own_body: CollisionObject3D) -> Vector3:
	var direction := -camera.global_basis.z
	# Erst neben dem eigenen Koerper anfangen, sonst trifft man Dinge im Ruecken.
	var from := camera.global_position + direction * arm.get_hit_length()
	var to := from + direction * SHOT_RANGE
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [own_body.get_rid()]
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.position if hit else to


## Ein Client bittet: "Ich habe auf diesen Punkt geschossen."
@rpc("any_peer", "call_local", "reliable")
func request_shot(target: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	var shooter := get_player(id)
	if shooter == null or not stats.has(id) or stats[id].hp <= 0 or not target.is_finite():
		return
	# Zu Fuss schiesst man mit der eigenen Waffe, im Hubschrauber mit der Bordwaffe.
	var weapon: Dictionary = Classes.LIST[stats[id].class_id]
	var from := shooter.eye_position()
	var own_bodies: Array[RID] = [shooter.get_rid()]
	var heli := Helicopter.piloted_by(get_tree(), id)
	if heli:
		weapon = HeliWeapons.GUN
		from = heli.muzzle_position()
		own_bodies.append(heli.get_rid())
	# Schneller als die eigene Waffe darf niemand schiessen, auch kein Schummler.
	# 20 % Spielraum, weil Nachrichten im Netz mal schneller, mal langsamer ankommen.
	var min_gap := int(weapon.gap * 800.0)
	var now := Time.get_ticks_msec()
	if now - int(_last_shot.get(id, -10000)) < min_gap:
		return
	if heli and not heli.weapons.server_may_fire():
		return   # Die Bordwaffe ist ueberhitzt.
	_last_shot[id] = now

	# Der Server rechnet den Schuss selbst nach und glaubt dem Client keinen Treffer.
	var direction := from.direction_to(target)
	if direction.is_zero_approx():
		return
	var end := from + direction * SHOT_RANGE
	var query := PhysicsRayQueryParameters3D.create(from, end)
	query.exclude = own_bodies
	var hit := shooter.get_world_3d().direct_space_state.intersect_ray(query)
	if hit:
		end = hit.position
		if hit.collider is Player:
			_hit_player(hit.collider, end, id, weapon.damage)
		elif hit.collider is Helicopter:
			_hit_heli(hit.collider, Helicopter.SHOT_DAMAGE, id)
	_show_shot.rpc(id, end)


func _hit_player(victim: Player, point: Vector3, shooter_id: int, damage: int) -> void:
	var victim_id := victim.name.to_int()
	if not stats.has(victim_id) or stats[victim_id].hp <= 0:
		return
	if point.y - victim.global_position.y > HEAD_HEIGHT:
		damage *= HEAD_FACTOR
	_damage_player(victim_id, damage, shooter_id)


func _same_team(a: int, b: int) -> bool:
	return stats.has(a) and stats.has(b) and stats[a].team == stats[b].team


func _damage_player(victim_id: int, damage: int, shooter_id: int) -> void:
	if not stats.has(victim_id) or stats[victim_id].hp <= 0 or _same_team(victim_id, shooter_id):
		return   # Mitspieler kann man nicht treffen.
	_confirm_hit.rpc_id(shooter_id)
	if damage >= stats[victim_id].hp:
		eliminate(victim_id, shooter_id)
	else:
		stats[victim_id].hp -= damage
		_send_stats.rpc(stats)


func _hit_heli(heli: Helicopter, damage: int, shooter_id: int) -> void:
	if not heli.intact or (heli.pilot != 0 and _same_team(heli.pilot, shooter_id)):
		return
	_confirm_hit.rpc_id(shooter_id)
	heli.take_damage(damage, shooter_id)


# --- Raketen ---

## Nur Server.
func launch_rocket(shooter_id: int, from: Vector3, direction: Vector3, heli: Helicopter) -> void:
	var rocket_id := _next_rocket
	_next_rocket += 1
	_show_rocket.rpc(rocket_id, shooter_id, from, direction)
	var rocket: Rocket = _rockets[rocket_id]
	rocket.ignore = [heli.get_rid()]
	rocket.on_hit = _rocket_hit.bind(rocket_id, heli)


## Nur Server: Schaden fuer alle in der Naehe, in der Mitte am meisten.
func _rocket_hit(rocket: Rocket, point: Vector3, rocket_id: int, own_heli: Helicopter) -> void:
	var shooter_id := rocket.shooter_id
	_end_rocket.rpc(rocket_id, point)
	if not stats.has(shooter_id):
		return   # Der Schuetze hat das Spiel verlassen.
	for player: Player in players.get_children():
		var center := player.global_position + Vector3.UP
		var distance := point.distance_to(center)
		if player.vehicle or distance > ROCKET_RADIUS or _wall_between(point, center):
			continue
		var damage := roundi(lerpf(ROCKET_MAX_DAMAGE, ROCKET_MIN_DAMAGE, distance / ROCKET_RADIUS))
		_damage_player(player.name.to_int(), damage, shooter_id)
	for heli: Helicopter in get_tree().get_nodes_in_group("helicopters"):
		if heli != own_heli and point.distance_to(heli.global_position + Vector3.UP) < ROCKET_RADIUS:
			_hit_heli(heli, Helicopter.ROCKET_DAMAGE, shooter_id)


func _wall_between(from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to)
	var hit := world.get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and hit.collider is StaticBody3D


@rpc("authority", "call_local", "reliable")
func _show_rocket(rocket_id: int, shooter_id: int, from: Vector3, direction: Vector3) -> void:
	var rocket := Rocket.new()
	rocket.direction = direction
	rocket.shooter_id = shooter_id
	rocket.position = from
	_rockets[rocket_id] = rocket
	world.add_child(rocket)


@rpc("authority", "call_local", "reliable")
func _end_rocket(rocket_id: int, point: Vector3) -> void:
	Toon.explosion(world, point, ROCKET_RADIUS * 0.7)
	var rocket: Variant = _rockets.get(rocket_id)
	if is_instance_valid(rocket):
		rocket.queue_free()
	_rockets.erase(rocket_id)


# --- Eliminieren und Wiedereinstieg ---

## Nur Server. winner_id 0 bedeutet: selbst abgestuerzt.
func eliminate(loser_id: int, winner_id: int) -> void:
	if not stats.has(loser_id) or stats[loser_id].hp <= 0:
		return
	stats[loser_id].hp = 0
	stats[loser_id].outs += 1
	var winner_name := ""
	if stats.has(winner_id):
		stats[winner_id].points += 1
		winner_name = stats[winner_id].name
	_announce_elimination.rpc(winner_name, stats[loser_id].name)
	get_tree().create_timer(RESPAWN_SECONDS).timeout.connect(_respawn.bind(loser_id))
	_send_stats.rpc(stats)


func _respawn(id: int) -> void:
	# Der Spieler koennte in der Zwischenzeit gegangen sein.
	if not stats.has(id):
		return
	stats[id].hp = Classes.LIST[stats[id].class_id].hp
	_move_player.rpc(id, world.random_spawn(stats[id].team))
	_send_stats.rpc(stats)


# --- Nachrichten vom Server an alle ---

@rpc("authority", "call_local", "reliable")
func _send_stats(new_stats: Dictionary) -> void:
	stats = new_stats
	for id: int in stats:
		var player := get_player(id)
		if player:
			player.set_alive(stats[id].hp > 0)
	stats_changed.emit()


@rpc("authority", "call_local", "reliable")
func _move_player(id: int, pos: Vector3) -> void:
	var player := get_player(id)
	if player:
		player.teleport(pos)


@rpc("authority", "call_local", "unreliable")
func _show_shot(id: int, end: Vector3) -> void:
	var player := get_player(id)
	if player:
		player.show_shot(end)


@rpc("authority", "call_local", "reliable")
func _confirm_hit() -> void:
	hit_confirmed.emit()


@rpc("authority", "call_local", "reliable")
func _announce_elimination(winner: String, loser: String) -> void:
	eliminated.emit(winner, loser)
