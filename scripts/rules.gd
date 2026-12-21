class_name Rules
extends Node
## Spielregeln: Leben, Treffer, Punkte, Wiedereinstieg.
## Wichtig: Entscheiden darf hier nur der Server. Clients duerfen nur bitten.
## @rpc markiert Funktionen, die ein PC auf einem anderen PC ausloesen kann.

signal stats_changed
signal eliminated(winner: String, loser: String)
signal hit_confirmed(out: bool)   # out = das Ziel ist eliminiert

const HEAD_HEIGHT := 1.45
const HEAD_FACTOR := 2
const SHOT_RANGE := 150.0
const RESPAWN_SECONDS := 3.0
const ROCKET_MIN_DAMAGE := 25.0    # am Rand der Explosion, in der Mitte zaehlt weapons.gd
const BOT_COUNT := 3   # Gegner vom Computer, damit man auch allein spielen kann.

## Pro Spieler-Nummer: { name, class_id, team, hp, points, outs }
## Uebungsgegner haben negative Nummern: -1, -2, -3.
var stats := {}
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
	if id != 1:
		_use_map.rpc_id(id, world.map_id)   # Zuerst die Karte, dann die Figur.
	_add(id, clean_name, clampi(class_id, 0, Classes.LIST.size() - 1), _smaller_team())
	if id != 1:
		for heli: Helicopter in get_tree().get_nodes_in_group("helicopters"):
			heli.send_state_to(id)


func add_bots() -> void:
	# Namen wie "Sniper 1": Jede Klasse zaehlt fuer sich.
	for i in BOT_COUNT:
		var class_id := i % Classes.LIST.size()
		var number := floori(float(i) / Classes.LIST.size()) + 1
		_add(-1 - i, "%s %d" % [Classes.LIST[class_id].name, number], class_id, Classes.NO_TEAM)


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
	return aim_along(camera.global_position, -camera.global_basis.z, arm.get_hit_length(), own_body)


## Was trifft ein Strahl von "origin" in diese Richtung? "skip" Meter am Anfang zaehlen nicht,
## sonst traefe man Dinge im Ruecken des eigenen Koerpers.
static func aim_along(origin: Vector3, direction: Vector3, skip: float, own_body: CollisionObject3D) -> Vector3:
	var from := origin + direction * skip
	var to := from + direction * SHOT_RANGE
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [own_body.get_rid()]
	var hit := own_body.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.position if hit else to


## Nur Server: Kugel, Messer, Rakete oder Granate losschicken.
func launch(kind: String, shooter_id: int, from: Vector3, direction: Vector3) -> void:
	if direction.is_zero_approx():
		return
	var explodes: bool = Weapons.DATA[kind].has("radius")
	var rocket_id := 0   # Raketen und Granaten bekommen eine Nummer, damit alle dieselbe meinen.
	if explodes:
		rocket_id = _next_rocket
		_next_rocket += 1
	_show_projectile.rpc(kind, shooter_id, from, direction, rocket_id)
	var projectile := _create_projectile(kind, shooter_id, from, direction, rocket_id)
	# Nur das Geschoss auf dem Server darf Schaden machen. Dem Client glauben wir keinen Treffer.
	projectile.on_hit = _explosive_hit.bind(rocket_id) if explodes else _bullet_hit


@rpc("authority", "call_remote", "reliable")
func _show_projectile(kind: String, shooter_id: int, from: Vector3, direction: Vector3, rocket_id: int) -> void:
	_create_projectile(kind, shooter_id, from, direction, rocket_id)


## Laeuft auf jedem PC: Geschoss, Knall und Bewegung des Schuetzen.
func _create_projectile(kind: String, shooter_id: int, from: Vector3, direction: Vector3, rocket_id: int) -> Projectile:
	var projectile := Projectile.new()
	projectile.kind = kind
	projectile.shooter_id = shooter_id
	projectile.velocity = direction * Weapons.DATA[kind].speed
	projectile.position = from
	projectile.visual_start = from
	var shooter := get_player(shooter_id)
	if shooter:
		projectile.ignore.append(shooter.get_rid())
		if kind != "minigun" and kind != "rocket":
			if not shooter.is_mine():
				shooter.weapons.show_remote_shot(kind)
			projectile.visual_start = shooter.muzzle_position()
		elif kind == "minigun" and not shooter.is_mine():
			Sfx.play_at("minigun", from)
	var heli := Helicopter.piloted_by(get_tree(), shooter_id)
	if heli:
		projectile.ignore.append(heli.get_rid())
	if rocket_id != 0:
		_rockets[rocket_id] = projectile
		if kind == "rocket":
			Sfx.play_at("rocket", from)
	world.add_child(projectile)
	return projectile


## Nur Server.
func _bullet_hit(projectile: Projectile, hit: Dictionary) -> void:
	var data: Dictionary = Weapons.DATA[projectile.kind]
	if hit.collider is Player:
		_hit_player(hit.collider, hit.position, projectile.shooter_id, data.damage)
	elif hit.collider is Helicopter:
		_hit_heli(hit.collider, data.heli_damage, projectile.shooter_id)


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
	_confirm_hit_to(shooter_id, damage >= stats[victim_id].hp)
	var victim := get_player(victim_id)
	if victim and victim.brain:
		victim.brain.alert(_body_of(shooter_id))
	if damage >= stats[victim_id].hp:
		eliminate(victim_id, shooter_id)
	else:
		stats[victim_id].hp -= damage
		_send_stats.rpc(stats)


## Die Figur dieses Spielers, oder sein Hubschrauber, falls er gerade fliegt.
func _body_of(id: int) -> Node3D:
	var heli := Helicopter.piloted_by(get_tree(), id)
	return heli if heli else get_player(id)


## Der Schuetze koennte das Spiel verlassen haben, waehrend die Kugel noch flog.
func _confirm_hit_to(id: int, out: bool) -> void:
	if id > 0 and stats.has(id):   # Bots brauchen keinen Hitmarker.
		_confirm_hit.rpc_id(id, out)


func _hit_heli(heli: Helicopter, damage: int, shooter_id: int) -> void:
	if not heli.intact or (heli.pilot != 0 and _same_team(heli.pilot, shooter_id)):
		return
	_confirm_hit_to(shooter_id, damage >= heli.hp)
	heli.take_damage(damage, shooter_id)


# --- Raketen und Granaten ---

## Nur Server: Schaden fuer alle in der Naehe.
func _explosive_hit(rocket: Projectile, hit: Dictionary, rocket_id: int) -> void:
	var shooter_id := rocket.shooter_id
	var data: Dictionary = Weapons.DATA[rocket.kind]
	var own_heli := Helicopter.piloted_by(get_tree(), shooter_id)
	# Etwas vor der Wand explodieren, damit der Knall nicht in ihr steckt.
	var point: Vector3 = hit.position - rocket.velocity.normalized() * 0.3
	_end_rocket.rpc(rocket_id, point, data.radius)
	if not stats.has(shooter_id):
		return   # Der Schuetze hat das Spiel verlassen.
	for player: Player in players.get_children():
		var center := player.global_position + Vector3.UP
		var distance := point.distance_to(center)
		if player.vehicle or distance > data.radius or _wall_between(point, center):
			continue
		var id := player.name.to_int()
		_damage_player(id, _blast_damage(data, distance, _full_hp(id)), shooter_id)
	for heli: Helicopter in get_tree().get_nodes_in_group("helicopters"):
		if heli != own_heli and point.distance_to(heli.global_position + Vector3.UP) < data.radius:
			var damage: int = data.get("heli_damage", _blast_damage(data, 0.0, Helicopter.MAX_HP))
			_hit_heli(heli, damage, shooter_id)


func _full_hp(id: int) -> int:
	return Classes.LIST[stats[id].class_id].hp if stats.has(id) else 1


## Granate: immer derselbe Anteil am vollen Leben, egal welche Klasse.
## Aufgerundet, damit drei Granaten (3 x 2/6) wirklich reichen.
## Rakete: in der Mitte am meisten, am Rand weniger.
func _blast_damage(data: Dictionary, distance: float, full_hp: int) -> int:
	if data.has("hp_share"):
		return ceili(full_hp * data.hp_share)
	return roundi(lerpf(data.damage, ROCKET_MIN_DAMAGE, distance / data.radius))

func _wall_between(from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to)
	var hit := world.get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and hit.collider is StaticBody3D


@rpc("authority", "call_local", "reliable")
func _end_rocket(rocket_id: int, point: Vector3, radius: float) -> void:
	Toon.explosion(world, point, radius * 0.7)
	Sfx.play_at("explosion", point, 6.0 if radius > 4.0 else 1.0)   # Granaten knallen dreimal, darum leiser.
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

@rpc("authority", "reliable")
func _use_map(map_id: int) -> void:
	world.load_map(map_id)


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


@rpc("authority", "call_local", "reliable")
func _confirm_hit(out: bool) -> void:
	hit_confirmed.emit(out)


@rpc("authority", "call_local", "reliable")
func _announce_elimination(winner: String, loser: String) -> void:
	eliminated.emit(winner, loser)
