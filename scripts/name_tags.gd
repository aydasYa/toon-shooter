class_name NameTags
extends Node
## Namen ueber den Koepfen und die rote Umrandung beim Zielen.
## Laeuft auf jedem PC nur fuer den eigenen Bildschirm.
## Hinter Waenden sieht man keinen Namen, sonst koennte sich niemand verstecken.

const SIGHT_ALPHA := 0.65      # Name, wenn die Figur in Sichtweite ist (1 = deckend)
const AIM_ALPHA := 1.0         # Name, wenn man darauf zielt
const OUTLINE_ALPHA := 0.55    # Dezente Umrandung (0 = unsichtbar)
const NAME_RANGE := 70.0       # Weiter weg sieht man den Namen nur beim Draufzielen.
const HEIGHT := 2.35           # Meter ueber dem Boden
const ENEMY := Color("fff4e0")
const ENEMY_AIMED := Color("ff8f80")
const FRIEND := Color("9fd4ff")

var aimed: Player              # Auf diesen Gegner zielt man gerade.

var _rules: Rules
var _tags := {}                # Figur -> Label3D
var _seen := {}                # Figur -> sichtbar?
var _check_time := 0.0
var _outline: ShaderMaterial


func _init(rules: Rules) -> void:
	_rules = rules
	_outline = ShaderMaterial.new()
	_outline.shader = preload("res://shaders/target_outline.gdshader")
	_outline.set_shader_parameter("color", Color(1.0, 0.16, 0.12, OUTLINE_ALPHA))


func _physics_process(delta: float) -> void:
	var me := _rules.get_player(multiplayer.get_unique_id())
	var camera := get_viewport().get_camera_3d()
	if me == null or camera == null:
		return
	_set_aimed(_find_aimed(me, camera))
	_check_time -= delta
	var look := _check_time <= 0.0
	if look:
		_check_time = 0.1
	for player: Player in _rules.players.get_children():
		if player == me:
			continue
		if look:
			_seen[player] = _can_see(me, camera, player)
		_update_tag(delta, me, player)


func tag_of(player: Player) -> Label3D:
	return _tags.get(player)


func _update_tag(delta: float, me: Player, player: Player) -> void:
	if not _tags.has(player):
		_tags[player] = _create_tag(player)
		player.tree_exiting.connect(_forget.bind(player))
	var tag: Label3D = _tags[player]
	var entry: Dictionary = _rules.stats.get(player.name.to_int(), {})
	tag.text = entry.get("name", "")
	var alpha := 0.0
	if _is_there(player):
		if player == aimed:
			alpha = AIM_ALPHA
		elif _seen.get(player, false):
			alpha = SIGHT_ALPHA
	alpha = move_toward(tag.modulate.a, alpha, delta * 6.0)
	var color := FRIEND
	if player.team != me.team:
		color = ENEMY_AIMED if player == aimed else ENEMY
	tag.modulate = Color(color, alpha)
	tag.outline_modulate = Color(0.08, 0.08, 0.11, alpha)
	tag.visible = alpha > 0.01


func _create_tag(player: Player) -> Label3D:
	var tag := Label3D.new()
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.fixed_size = true         # Aus jeder Entfernung gleich gut lesbar
	tag.pixel_size = 0.0011
	tag.font_size = 30
	tag.outline_size = 10
	tag.no_depth_test = true
	tag.position.y = HEIGHT
	tag.modulate.a = 0.0
	player.add_child(tag)
	return tag


func _forget(player: Player) -> void:
	_tags.erase(player)
	_seen.erase(player)
	if aimed == player:
		aimed = null


func _is_there(player: Player) -> bool:
	return player.alive and player.vehicle == null


## Welcher Gegner liegt genau unter dem Fadenkreuz?
func _find_aimed(me: Player, camera: Camera3D) -> Player:
	if not me.alive:
		return null
	# Von aussen beginnt der Strahl erst auf Hoehe der eigenen Figur.
	var skip := 0.0
	if camera == me.camera:
		skip = me.arm.get_hit_length()
	var ahead := -camera.global_basis.z
	var from := camera.global_position + ahead * skip
	var hit := _ray(me, from, from + ahead * Rules.SHOT_RANGE)
	var player := hit.get("collider") as Player
	if player and _is_there(player) and player.team != me.team:
		return player
	return null


func _can_see(me: Player, camera: Camera3D, player: Player) -> bool:
	if not _is_there(player) or camera.global_position.distance_to(player.global_position) > NAME_RANGE:
		return false
	# Kopf oder Bauch reicht, dann sieht man ihn auch hinter einer halbhohen Mauer.
	for height: float in [1.7, 1.0]:
		var hit := _ray(me, camera.global_position, player.global_position + Vector3.UP * height)
		if hit.is_empty() or not hit.collider is StaticBody3D:
			return true
	return false


func _ray(me: Player, from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [me.get_rid()]
	if me.vehicle:
		query.exclude = [me.get_rid(), me.vehicle.get_rid()]
	return me.get_world_3d().direct_space_state.intersect_ray(query)


func _set_aimed(player: Player) -> void:
	if player == aimed:
		return
	if is_instance_valid(aimed):
		_draw_outline(aimed, null)
	aimed = player
	if aimed:
		_draw_outline(aimed, _outline)


func _draw_outline(player: Player, material: Material) -> void:
	for mesh: MeshInstance3D in player.figure.find_children("*", "MeshInstance3D", true, false):
		mesh.material_overlay = material
