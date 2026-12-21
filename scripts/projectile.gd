class_name Projectile
extends Node3D
## Alles, was fliegt: Kugel, Wurfmesser, Rakete oder Granate.
## Jeder PC rechnet dieselbe Flugkurve und zeigt sie an. Schaden macht nur der Server.

const BLEND_SECONDS := 0.12

var kind := "rifle"
var shooter_id := 0
var velocity := Vector3.ZERO
var ignore: Array[RID] = []
var visual_start := Vector3.ZERO     # Muendung der Waffe
var on_hit := Callable()             # Nur auf dem Server gesetzt.

var _path := Vector3.ZERO            # Echte Position auf der Flugkurve
var _offset := Vector3.ZERO
var _age := 0.0
var _smoke_time := 0.0
var _spinner: Node3D
var _data: Dictionary


func _ready() -> void:
	_data = Weapons.DATA[kind]
	_path = global_position
	# Die echte Bahn beginnt am Auge, man soll sie aber aus der Waffe kommen sehen.
	_offset = visual_start - _path
	_build()
	global_position = visual_start
	_face_flight()


func _physics_process(delta: float) -> void:
	_age += delta
	velocity.y -= _data.gravity * delta   # Bullet Drop: jedes Bild ein bisschen schneller nach unten.
	var to := _path + velocity * delta
	var query := PhysicsRayQueryParameters3D.create(_path, to)
	query.exclude = ignore
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit:
		_impact(hit)
		return
	_path = to
	if _age * _data.speed > Weapons.MAX_RANGE:
		if _data.has("radius") and on_hit.is_valid():
			on_hit.call(self, { "position": _path, "collider": null })
		queue_free()
		return
	global_position = _path + _offset * maxf(0.0, 1.0 - _age / BLEND_SECONDS)
	_face_flight()
	if kind == "knife":
		_spinner.rotate_x(-22.0 * delta)
	elif kind == "grenade":
		_spinner.rotate_x(-9.0 * delta)
	elif kind == "rocket":
		_make_smoke(delta)


func _impact(hit: Dictionary) -> void:
	if on_hit.is_valid():
		on_hit.call(self, hit)
	set_physics_process(false)
	if _data.has("radius"):
		# Die Explosion meldet der Server an alle (rules.gd), er raeumt das Geschoss auch weg.
		hide()
		get_tree().create_timer(2.0).timeout.connect(queue_free)
	elif kind == "knife" and hit.collider is StaticBody3D:
		# Das Messer bleibt ein paar Sekunden stecken.
		global_position = hit.position - velocity.normalized() * 0.12
		_spinner.rotation = Vector3.ZERO
		Sfx.play_at("knife_hit", hit.position)
		get_tree().create_timer(5.0).timeout.connect(queue_free)
	else:
		_puff(hit.position, 0.12, 0.2)
		queue_free()


func _face_flight() -> void:
	var direction := velocity.normalized()
	var up := Vector3.RIGHT if absf(direction.y) > 0.99 else Vector3.UP
	look_at(global_position + direction, up)


func _build() -> void:
	if kind == "rocket":
		Toon.box(self, Vector3(0.18, 0.18, 0.8), Vector3.ZERO, Color("e8e4d8"), 0.02)
		Toon.box(self, Vector3(0.2, 0.2, 0.2), Vector3(0, 0, -0.45), Color("d9472f"), 0.02)
		Toon.sphere(self, 0.16, Vector3(0, 0, 0.5), Color("ffb52e"), 0.0)
	elif kind == "grenade":
		_spinner = Node3D.new()
		add_child(_spinner)
		_spinner.add_child(WeaponModel.grenade(0.15))
	elif kind == "knife":
		_spinner = Node3D.new()
		add_child(_spinner)
		var model := WeaponModel.build("knife", 0.01)
		model.scale = Vector3.ONE * 1.5
		model.position.z = 0.12
		_spinner.add_child(model)
	else:
		var streak := Toon.box(self, Vector3(0.035, 0.035, 1.4), Vector3(0, 0, 0.7), Color.WHITE, 0.0)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color("ffe37a")
		streak.material_override = mat


func _make_smoke(delta: float) -> void:
	_smoke_time += delta
	if _smoke_time >= 0.03:
		_smoke_time = 0.0
		_puff(global_position - velocity.normalized() * 0.7, 0.2, 0.4)


func _puff(pos: Vector3, size: float, seconds: float) -> void:
	var puff := Toon.sphere(get_parent(), size, pos, Color("dddddd"), 0.0)
	var tween := puff.create_tween()
	tween.tween_property(puff, "scale", Vector3.ONE * 2.0, seconds * 0.35)
	tween.tween_property(puff, "scale", Vector3.ONE * 0.01, seconds)
	tween.tween_callback(puff.queue_free)
