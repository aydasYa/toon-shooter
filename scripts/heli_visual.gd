class_name HeliVisual
extends Node3D
## Das Aussehen des Hubschraubers und alle Comic-Bewegungen.
## Nur Optik: Die Kollision bleibt davon unberuehrt.

@export var visual_tilt_multiplier := 1.5     ## Wie uebertrieben er sich neigt
@export var turn_bank := 0.16                 ## Zusaetzlich in die Kurve legen
@export var visual_bobbing_strength := 0.12   ## Auf und ab beim Schweben, in Metern
@export var torque_kick := 0.16               ## Nase zuckt beim Steigen und Sinken kurz zur Seite
@export var dust_height := 7.0                ## Bis zu dieser Hoehe wirbelt der Rotor Staub auf
@export var landing_squash := 0.14            ## Wie stark er beim Aufsetzen einfedert

var body: Node3D               # Aussenhuelle, in der Cockpit-Ansicht unsichtbar.

var _rotor: Node3D
var _tail_rotor: Node3D
var _disc: MeshInstance3D      # Verwischte Scheibe, wenn der Rotor schnell dreht.
var _disc_material: StandardMaterial3D
var _time := 0.0
var _bob := 0.0
var _climb := 0.0              # Steigen, traege gemerkt. So gleicht der Heckrotor nach und nach aus.
var _ground: RayCast3D
var _dust: CPUParticles3D
var _turn := 0.0
var _squash := 0.0
var _squash_rate := 0.0


func _ready() -> void:
	_build()
	_build_dust()


## Beim Aufsetzen: je haerter, desto staerker federt er ein.
func land(impact: float) -> void:
	_squash_rate = clampf(impact / 6.0, 0.2, 1.2) * 9.0


## "ahead" ist das kleine Stueck seit dem letzten Physik-Schritt, siehe helicopter.gd.
func animate(delta: float, velocity: Vector3, turn_rate: float, tilt: Vector2, rotor_power: float,
		on_floor: bool, ahead: Transform3D) -> void:
	_time += delta
	_turn = lerpf(_turn, turn_rate, 1.0 - exp(-7.0 * delta))
	# Mehr Kraft am Hauptrotor dreht den Rumpf dagegen. Der Heckrotor braucht einen Moment dafuer.
	var climb := velocity.y / 10.0
	_climb = lerpf(_climb, climb, 1.0 - exp(-2.5 * delta))
	rotation.y = ahead.basis.get_euler().y + clampf(climb - _climb, -1.0, 1.0) * torque_kick * rotor_power
	rotation.x = tilt.y * visual_tilt_multiplier
	rotation.z = -tilt.x * visual_tilt_multiplier + clampf(_turn, -2.5, 2.5) * turn_bank

	# Schweben: leicht auf und ab, bei hohem Tempo weniger.
	var calm := rotor_power * clampf(1.0 - velocity.length() / 14.0, 0.0, 1.0)
	if on_floor:
		calm = 0.0
	_bob = lerpf(_bob, sin(_time * 1.9) * visual_bobbing_strength * calm, 1.0 - exp(-5.0 * delta))
	position = ahead.origin + Vector3.UP * _bob
	rotation.z += sin(_time * 1.3) * 0.02 * calm

	# Feder fuers Einfedern beim Landen
	_squash_rate += (-_squash * 160.0 - _squash_rate * 13.0) * delta
	_squash += _squash_rate * delta
	scale = Vector3(1.0 + _squash * landing_squash * 0.6, 1.0 - _squash * landing_squash,
			1.0 + _squash * landing_squash * 0.6)

	_rotor.rotate_y(rotor_power * 30.0 * delta)
	_tail_rotor.rotate_x(rotor_power * 38.0 * delta)
	_blow_dust(rotor_power)
	_disc.visible = rotor_power > 0.4
	_disc_material.albedo_color.a = 0.13 * clampf((rotor_power - 0.4) / 0.6, 0.0, 1.0)


func _build() -> void:
	body = Node3D.new()
	add_child(body)
	var paint := Color("6f8a4b")
	var dark := Color("2d3138")
	Toon.box(body, Vector3(1.8, 1.5, 3.0), Vector3(0, 1.25, 0), paint)
	Toon.box(body, Vector3(1.6, 1.0, 1.0), Vector3(0, 1.1, -1.9), Color("8fd3ec"))
	Toon.box(body, Vector3(0.45, 0.45, 3.4), Vector3(0, 1.5, 3.1), paint)
	Toon.box(body, Vector3(0.15, 1.3, 0.7), Vector3(0, 2.1, 4.6), Color("e8b52e"))
	Toon.box(body, Vector3(0.25, 0.4, 0.25), Vector3(0, 2.2, 0), dark)
	for side: float in [-1.0, 1.0]:
		Toon.box(body, Vector3(0.14, 0.14, 3.4), Vector3(0.9 * side, 0.08, -0.2), dark)
		Toon.box(body, Vector3(0.1, 0.5, 0.1), Vector3(0.8 * side, 0.33, 0.7), dark)
		Toon.box(body, Vector3(0.1, 0.5, 0.1), Vector3(0.8 * side, 0.33, -0.9), dark)

	# Minigun unter der Nase: sechs Laeufe im Kreis
	Toon.sphere(body, 0.25, Vector3(0, 0.5, -1.9), dark, 0.02)
	for i in 6:
		var around := Vector3(0.07, 0, 0).rotated(Vector3.BACK, TAU * i / 6.0)
		Toon.tube(body, 0.03, 0.9, Vector3(0, 0.45, -2.4) + around, Color("4b525b"), 0.012)
	Toon.tube(body, 0.12, 0.08, Vector3(0, 0.45, -2.6), dark, 0.012)

	# Raketenwerfer links und rechts
	for side: float in [-1.0, 1.0]:
		Toon.box(body, Vector3(0.5, 0.1, 0.5), Vector3(1.05 * side, 1.0, -0.4), dark)
		Toon.box(body, Vector3(0.45, 0.45, 1.3), Vector3(1.25 * side, 0.8, -0.5), Color("55652f"))
		for hole: float in [-0.1, 0.1]:
			Toon.sphere(body, 0.09, Vector3(1.25 * side + hole, 0.8, -1.15), Color("d9472f"), 0.0)

	_rotor = Node3D.new()
	_rotor.position = Vector3(0, 2.45, 0)
	add_child(_rotor)
	Toon.box(_rotor, Vector3(7.0, 0.06, 0.3), Vector3.ZERO, dark, 0.0)
	Toon.box(_rotor, Vector3(0.3, 0.06, 7.0), Vector3.ZERO, dark, 0.0)
	_tail_rotor = Node3D.new()
	_tail_rotor.position = Vector3(0.2, 2.2, 4.7)
	add_child(_tail_rotor)
	Toon.box(_tail_rotor, Vector3(0.05, 1.5, 0.14), Vector3.ZERO, dark, 0.0)
	Toon.box(_tail_rotor, Vector3(0.05, 0.14, 1.5), Vector3.ZERO, dark, 0.0)

	var circle := CylinderMesh.new()
	circle.top_radius = 3.5
	circle.bottom_radius = 3.5
	circle.height = 0.02
	_disc_material = StandardMaterial3D.new()
	_disc_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_disc_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_disc_material.albedo_color = Color(0.2, 0.22, 0.26, 0.0)
	_disc = MeshInstance3D.new()
	_disc.mesh = circle
	_disc.material_override = _disc_material
	_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_disc.position = _rotor.position
	add_child(_disc)


## Nah am Boden blaest der Rotor Comic-Staub nach aussen.
func _blow_dust(rotor_power: float) -> void:
	_dust.emitting = rotor_power > 0.6 and _ground.is_colliding() and is_visible_in_tree()
	if _dust.emitting:
		_dust.global_position = _ground.get_collision_point() + Vector3.UP * 0.2


func _build_dust() -> void:
	_ground = RayCast3D.new()
	_ground.position.y = 1.0
	_ground.target_position = Vector3.DOWN * (dust_height + 1.0)
	_ground.add_exception(get_parent() as CollisionObject3D)
	add_child(_ground)

	var puff := SphereMesh.new()
	puff.radius = 0.5
	puff.height = 1.0
	puff.radial_segments = 10
	puff.rings = 5
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.93, 0.87, 0.7, 0.55)
	puff.material = material
	var size := Curve.new()   # Klein anfangen, gross werden, verschwinden.
	size.add_point(Vector2(0.0, 0.2))
	size.add_point(Vector2(0.4, 1.0))
	size.add_point(Vector2(1.0, 0.0))

	_dust = CPUParticles3D.new()
	_dust.mesh = puff
	_dust.amount = 48
	_dust.lifetime = 0.9
	_dust.emitting = false
	_dust.top_level = true   # Bleibt am Boden, kippt nicht mit dem Hubschrauber.
	_dust.local_coords = false
	_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_dust.emission_ring_axis = Vector3.UP
	_dust.emission_ring_height = 0.1
	_dust.emission_ring_radius = 3.4
	_dust.emission_ring_inner_radius = 2.4
	_dust.direction = Vector3.UP
	_dust.spread = 30.0
	_dust.initial_velocity_min = 0.6
	_dust.initial_velocity_max = 1.4
	_dust.gravity = Vector3.ZERO
	_dust.radial_accel_min = 7.0
	_dust.radial_accel_max = 12.0
	_dust.scale_amount_min = 0.6
	_dust.scale_amount_max = 1.3
	_dust.scale_amount_curve = size
	add_child(_dust)
