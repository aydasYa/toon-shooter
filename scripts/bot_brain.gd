class_name BotBrain
extends RefCounted
## Das "Gehirn" eines Bots. Laeuft nur auf dem Server.
## Ein Bot spielt nach denselben Regeln wie du: Er sieht nur, was vor ihm liegt und nicht
## von Waenden verdeckt ist, braucht einen Moment zum Reagieren, dreht sich begrenzt schnell,
## schiesst in kurzen Salven, verzieht dabei und muss nachladen.

# Diese Werte darfst du gefahrlos aendern und ausprobieren:
## Genauigkeit von 0 bis 10. 10 = jeder Schuss sitzt. 6.6 = auf 20 Meter treffen etwa
## 66 von 100 Schuessen ein stehendes Ziel. Weiter weg oder bei Bewegung sind es weniger.
const ACCURACY := 6.6
const REACTION_MIN := 0.35        # So viele Sekunden braucht er, bis er auf dich reagiert.
const REACTION_MAX := 0.75
const TURN_SPEED := 4.0           # Drehtempo in Radiant pro Sekunde (4 = etwa 230 Grad)
const SIGHT := 45.0               # So weit sieht er, in Metern.
const HEARING := 6.0              # So nah bemerkt er dich auch von hinten.
const MEMORY := 6.0               # So lange sucht er dich, nachdem er dich verloren hat.
const FAIR_START := 3.0           # So lange laesst er dich nach dem Einstieg in Ruhe.
const DEGREES_PER_POINT := 0.35   # Fehler in Grad fuer jeden Punkt, der an 10 fehlt.
## Schiessen Bots auch auf Hubschrauber? Erstmal nicht.
const ATTACK_HELICOPTERS := false
## Lieblingsabstand zum Ziel in Metern, je Waffe
const DISTANCE := { "rifle": 14.0, "sniper": 28.0, "mg": 11.0 }
## Schuesse pro Salve: von, bis
const BURST := { "rifle": Vector2i(3, 5), "sniper": Vector2i(1, 1), "mg": Vector2i(5, 9) }

## Auf false laufen die Bots nur im Kreis und schiessen nicht (fuer die Tests).
static var attack := true

var player: Player
var target: Node3D                # Player oder Helicopter
var sees_target := false

var _seen_for := 0.0              # So lange sieht er das Ziel schon.
var _lost_for := 0.0
var _reaction := 0.5
var _look_time := 0.0
var _last_seen := Vector3.ZERO
var _aim_point := Vector3.ZERO    # Hierhin zielt er gerade, zieht dem Ziel nach.
var _burst_left := 0
var _pause := 0.0
var _strafe := 1.0
var _strafe_time := 0.0
var _path := PackedVector3Array()
var _path_step := 0
var _path_time := 0.0
var _goal := Vector3.ZERO
var _has_goal := false
var _stuck_time := 0.0


func _init(owner: Player) -> void:
	player = owner


## Nach dem Wiedereinstieg faengt er von vorn an.
func reset() -> void:
	target = null
	sees_target = false
	_burst_left = 0
	_pause = 0.0
	_has_goal = false
	_path.clear()


## Er wurde getroffen und merkt, aus welcher Richtung.
func alert(attacker: Node3D) -> void:
	if attacker == null or sees_target or not _is_valid(attacker):
		return
	target = attacker
	_last_seen = attacker.global_position
	_lost_for = 0.0
	_seen_for = 0.0


func think(delta: float) -> void:
	_look_time -= delta
	if _look_time <= 0.0:
		_look_time = 0.15
		_look_around()
	_pause -= delta
	if target and sees_target:
		_seen_for += delta
		_last_seen = target.global_position
		_fight(delta)
		return
	player.aiming = false
	_burst_left = 0
	if target:
		_lost_for += delta
		if _lost_for > MEMORY or player.global_position.distance_to(_last_seen) < 2.0:
			target = null
		_go(delta, _last_seen, Player.SPRINT_SPEED * 0.8)
	else:
		_patrol(delta)


# --- Sehen ---

func _look_around() -> void:
	if target and not _is_valid(target):
		target = null
		sees_target = false
	var best: Node3D = null
	var best_distance := SIGHT
	for candidate in _enemies():
		var distance := player.global_position.distance_to(candidate.global_position)
		# Das jetzige Ziel nicht bei jeder Kleinigkeit wechseln.
		if candidate == target:
			distance *= 0.7
		if distance < best_distance and can_see(candidate):
			best = candidate
			best_distance = distance
	if best == null:
		sees_target = false
		return
	if best != target or not sees_target:
		_seen_for = 0.0
		_reaction = randf_range(REACTION_MIN, REACTION_MAX)
		_aim_point = player.eye_position() - player.global_basis.z * best_distance
	target = best
	sees_target = true
	_lost_for = 0.0


## Alle Menschen zu Fuss, und Hubschrauber nur, wenn ATTACK_HELICOPTERS an ist. Bots lassen sich gegenseitig in Ruhe.
func _enemies() -> Array[Node3D]:
	var found: Array[Node3D] = []
	for other: Player in player.rules.players.get_children():
		if _is_valid(other):
			found.append(other)
	for heli: Helicopter in player.get_tree().get_nodes_in_group("helicopters"):
		if _is_valid(heli):
			found.append(heli)
	return found


func _is_valid(node: Node3D) -> bool:
	if not is_instance_valid(node) or node.is_queued_for_deletion():
		return false
	if node is Player:
		return not node.is_dummy and node.alive and node.vehicle == null \
				and Time.get_ticks_msec() - node.alive_since > FAIR_START * 1000.0
	return ATTACK_HELICOPTERS and node.intact and node.pilot > 0


func can_see(node: Node3D) -> bool:
	var eye := player.eye_position()
	var point := _center(node)
	var way := point - eye
	if way.length() > HEARING:
		var flat := Vector3(way.x, 0.0, way.z).normalized()
		if flat.dot(-player.global_basis.z) < 0.2:
			return false   # Hinter ihm oder weit an der Seite
	var query := PhysicsRayQueryParameters3D.create(eye, point)
	query.exclude = [player.get_rid()]
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or hit.collider == node


func _center(node: Node3D) -> Vector3:
	return node.global_position + Vector3.UP * (1.0 if node is Player else 1.2)


# --- Kaempfen ---

func _fight(delta: float) -> void:
	player.aiming = true
	var kind := player.weapons.gun_kind()
	var point := _center(target)
	var distance := player.global_position.distance_to(point)
	# Ein geuebter Mensch haelt etwas vor. Trotzdem hinkt er ploetzlichen Wechseln hinterher.
	var flight_time: float = distance / Weapons.DATA[kind].speed
	point += target.velocity * (flight_time + 0.08)
	_aim_point = _aim_point.lerp(point, 1.0 - exp(-8.0 * delta))
	var facing := _turn_to(delta, _aim_point)

	_move_in_fight(delta, distance, DISTANCE[kind])
	if _seen_for < _reaction or facing > 0.12 or _pause > 0.0:
		return
	if _burst_left <= 0:
		_burst_left = randi_range(BURST[kind].x, BURST[kind].y)
	# Am Anfang ist er hektisch, nach einer Sekunde wird er ruhiger.
	var calm := clampf(_seen_for - _reaction, 0.0, 1.0)
	var error := aim_error(ACCURACY) * lerpf(1.8, 1.0, calm)
	if player.weapons.bot_shoot(_aim_point, error):
		_burst_left -= 1
		if _burst_left <= 0:
			_pause = randf_range(0.5, 1.1)


## Wie viele Grad verzieht er im Mittel?
static func aim_error(accuracy: float) -> float:
	return (10.0 - clampf(accuracy, 0.0, 10.0)) * DEGREES_PER_POINT


## Menschlicher Fehler: meistens knapp daneben, selten weit (Glockenkurve).
static func shaky(direction: Vector3, error: float) -> Vector3:
	var side := direction.cross(Vector3.UP).normalized()
	if side.is_zero_approx():
		side = Vector3.RIGHT
	var turned := direction.rotated(Vector3.UP, deg_to_rad(randfn(0.0, error)))
	return turned.rotated(side, deg_to_rad(randfn(0.0, error)))


## Dreht sich begrenzt schnell und gibt zurueck, wie weit er noch daneben schaut.
func _turn_to(delta: float, point: Vector3) -> float:
	var way := point - player.eye_position()
	var yaw := atan2(-way.x, -way.z)
	var pitch := clampf(atan2(way.y, Vector2(way.x, way.z).length()), -1.2, 1.2)
	player.rotation.y = rotate_toward(player.rotation.y, yaw, TURN_SPEED * delta)
	player.head.rotation.x = rotate_toward(player.head.rotation.x, pitch, TURN_SPEED * delta)
	return absf(angle_difference(player.rotation.y, yaw)) + absf(pitch - player.head.rotation.x)


## Abstand halten und dabei seitlich ausweichen.
func _move_in_fight(delta: float, distance: float, wanted: float) -> void:
	_strafe_time -= delta
	if _strafe_time <= 0.0:
		_strafe_time = randf_range(0.7, 1.8)
		_strafe = [-1.0, 0.0, 1.0].pick_random()
	if player.is_on_wall():
		_strafe = -_strafe if _strafe != 0.0 else 1.0
		_strafe_time = 0.8
	var ahead := 0.0
	if distance > wanted * 1.3:
		ahead = -1.0
	elif distance < wanted * 0.6:
		ahead = 0.8
	player.sprinting = false
	player.walk(Vector2(_strafe, ahead).limit_length(), Player.WALK_SPEED * 0.75, delta)


# --- Laufen ---

## Niemand zu sehen: zu einem Punkt laufen, oft in die Naehe eines Menschen.
func _patrol(delta: float) -> void:
	if not _has_goal or player.global_position.distance_to(_goal) < 2.0:
		var map := player.rules.world.map
		var area := map.bot_area
		_goal = Vector3(randf_range(-area.x, area.x), 0.0, randf_range(-area.y, area.y))
		var humans := _enemies()
		if not humans.is_empty() and randf() < 0.6:
			var near: Vector3 = humans.pick_random().global_position
			_goal = Vector3(near.x + randf_range(-12, 12), 0.0, near.z + randf_range(-12, 12))
		var edge := map.size / 2.0 - 4.0
		_goal = _goal.clamp(Vector3(-edge, 0, -edge), Vector3(edge, 0, edge))
		_has_goal = true
		_path_time = 0.0
	_go(delta, _goal, Player.WALK_SPEED)


## Folgt einem Weg um Haeuser und Kisten herum. Den Weg berechnet Godot (siehe world.gd).
func _go(delta: float, goal: Vector3, speed: float) -> void:
	_path_time -= delta
	if _path_time <= 0.0:
		_path_time = 1.5
		var map := player.get_world_3d().navigation_map
		_path = NavigationServer3D.map_get_path(map, player.global_position, goal, true)
		_path_step = 0
	while _path_step < _path.size() and _flat_distance(_path[_path_step]) < 0.6:
		_path_step += 1
	if _path_step >= _path.size():
		_has_goal = false   # Angekommen, oder es gibt keinen Weg.
		player.walk(Vector2.ZERO, speed, delta)
		return

	var next := _path[_path_step]
	_turn_to(delta, Vector3(next.x, player.eye_position().y, next.z))
	var way := (next - player.global_position) * Vector3(1, 0, 1)
	var local := way.normalized() * player.global_basis
	player.sprinting = speed > Player.WALK_SPEED
	player.walk(Vector2(local.x, local.z), speed, delta)

	# Haengt er fest, sucht er sich etwas anderes.
	_stuck_time = _stuck_time + delta if player.velocity.length() < 0.5 else 0.0
	if _stuck_time > 1.0:
		_stuck_time = 0.0
		_has_goal = false
		_path_time = 0.0
		target = null


func _flat_distance(point: Vector3) -> float:
	return Vector2(point.x - player.global_position.x, point.z - player.global_position.z).length()
