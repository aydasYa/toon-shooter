class_name Rocket
extends Node3D
## Eine fliegende Rakete. Jeder PC zeigt sie an, aber nur der Server prueft Treffer.

const SPEED := 55.0
const LIFE_SECONDS := 4.0
const SMOKE_GAP := 0.03

var direction := Vector3.FORWARD
var shooter_id := 0
var on_hit := Callable()          # Nur auf dem Server gesetzt.
var ignore: Array[RID] = []

var _age := 0.0
var _smoke_time := 0.0


func _ready() -> void:
	Toon.box(self, Vector3(0.18, 0.18, 0.8), Vector3.ZERO, Color("e8e4d8"), 0.02)
	Toon.box(self, Vector3(0.2, 0.2, 0.2), Vector3(0, 0, -0.45), Color("d9472f"), 0.02)
	Toon.sphere(self, 0.16, Vector3(0, 0, 0.5), Color("ffb52e"), 0.0)
	var up := Vector3.RIGHT if absf(direction.y) > 0.99 else Vector3.UP
	look_at(global_position + direction, up)


func _physics_process(delta: float) -> void:
	var from := global_position
	var to := from + direction * SPEED * delta
	_age += delta
	if on_hit.is_valid():
		var query := PhysicsRayQueryParameters3D.create(from, to)
		query.exclude = ignore
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit:
			# Etwas vor der Wand explodieren, damit der Knall nicht in ihr steckt.
			on_hit.call(self, hit.position - direction * 0.3)
			return
		if _age > LIFE_SECONDS:
			on_hit.call(self, to)
			return
	elif _age > LIFE_SECONDS + 1.0:
		queue_free()   # Falls die Nachricht vom Server verloren ging.
	global_position = to
	_make_smoke(delta)


func _make_smoke(delta: float) -> void:
	_smoke_time += delta
	if _smoke_time < SMOKE_GAP:
		return
	_smoke_time = 0.0
	var puff := Toon.sphere(get_parent(), 0.2, position - direction * 0.7, Color("dddddd"), 0.0)
	var tween := puff.create_tween()
	tween.tween_property(puff, "scale", Vector3.ONE * 2.0, 0.15)
	tween.tween_property(puff, "scale", Vector3.ONE * 0.01, 0.4)
	tween.tween_callback(puff.queue_free)
