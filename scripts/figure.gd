class_name Figure
extends Node3D
## Die sichtbare Spielfigur mit allen Bewegungen.
## Die Modelle haben kein Knochengeruest. Darum zerlegen wir sie: Kopf, Rumpf und
## Stiefel bleiben, Arme und Beine werden durch bewegliche ersetzt (siehe limb.gd).
##
## Achtung bei den Koordinaten: Die Modelle schauen nach +Z, ihre rechte Seite ist -X.
## Alle Rechnungen hier passieren in diesem "Modell-Raum" (_space).

const SPECS := [
	{   # Soldier
		"hip": Vector3(0.13, 0.8, 0), "ankle": Vector3(0.13, 0.2, 0.02),
		"leg_radii": [0.125, 0.1, 0.085], "shoulder": Vector3(0.3, 1.32, 0),
		"arm_radii": [0.105, 0.08, 0.07], "arm": Vector2(0.31, 0.33), "neck": 1.43,
		"eye": Vector3(-0.07, 1.605, 0.18), "gun": Vector3(-0.1, 1.04, 0.18),
		"arm_parts": 10, "hands": [4, 9], "lower_arm": 1, "scale": 1.15,
	},
	{   # Sniper
		"hip": Vector3(0.1, 1.0, 0), "ankle": Vector3(0.1, 0.18, 0.02),
		"leg_radii": [0.09, 0.072, 0.062], "shoulder": Vector3(0.22, 1.5, 0),
		"arm_radii": [0.075, 0.06, 0.052], "arm": Vector2(0.33, 0.35), "neck": 1.6,
		"eye": Vector3(-0.055, 1.815, 0.19), "gun": Vector3(0.44, 0, 0.13),
		"arm_parts": 8, "hands": [3, 7], "lower_arm": 0, "scale": 1.15,
	},
	{   # Gunner
		"hip": Vector3(0.2, 0.72, 0), "ankle": Vector3(0.21, 0.24, 0.02),
		"leg_radii": [0.18, 0.16, 0.13], "shoulder": Vector3(0.56, 1.36, 0),
		"arm_radii": [0.17, 0.175, 0.15], "arm": Vector2(0.42, 0.5), "neck": 1.6,
		"eye": Vector3(-0.06, 1.745, 0.2), "gun": Vector3(-0.12, 0.93, 0.1),
		"arm_parts": 16, "hands": [7, 15], "lower_arm": 4, "scale": 1.5,
	},
]
const LEG_PARTS := 6   # Stiefel, Sohle, Hose (3 Teile), Knieschoner

# Diese Werte setzt player.gd in jedem Schritt, danach ruft es animate() auf.
var local_velocity := Vector3.ZERO   # Bewegung aus Sicht der Figur
var grounded := true
var sprinting := false
var aiming := false
var pitch := 0.0
var knife_out := false
var reload := -1.0                   # 0 bis 1 waehrend des Nachladens, sonst -1
var throwing := -1.0                 # 0 bis 1 waehrend des Wurfs, sonst -1
var grenade_out := false             # Wirft gerade Granaten statt des Messers.

var gun: WeaponModel
var knife: WeaponModel
var grenade: Node3D
var sleeve_material: Material
var glove_material: Material

var _spec: Dictionary
var _space: Node3D
var _torso: Node3D
var _head: Node3D
var _legs: Array[Limb] = []
var _boots: Array[Node3D] = []
var _knees: Array[Node3D] = []
var _arms: Array[Limb] = []          # 0 = rechts, 1 = links
var _hands: Array[Node3D] = []
var _phase := 0.0
var _run := 0.0
var _air := 0.0
var _squash := 0.0
var _aim := 0.0
var _sprint := 0.0
var _recoil := 0.0
var _was_grounded := true


func setup(class_id: int, team: int) -> void:
	_spec = SPECS[class_id]
	_space = Node3D.new()
	_space.rotation.y = PI
	add_child(_space)
	_torso = _pivot(_space, Vector3(0, _spec.hip.y, 0))
	_head = _pivot(_torso, Vector3(0, _spec.neck - _spec.hip.y, 0))

	var source := Classes.load_model(class_id, team)
	add_child(source)
	_take_apart(source)
	remove_child(source)
	source.queue_free()

	gun = WeaponModel.build(Classes.LIST[class_id].weapon, 0.01)
	knife = WeaponModel.build("knife", 0.008)
	for weapon: WeaponModel in [gun, knife]:
		weapon.scale = Vector3.ONE * _spec.scale
		_space.add_child(weapon)
	knife.scale = Vector3.ONE * 1.4
	grenade = WeaponModel.grenade(0.11)
	_space.add_child(grenade)
	animate(0.0)


func kick() -> void:
	_recoil = 1.0


func muzzle_position() -> Vector3:
	return gun.to_global(gun.muzzle)


# --- Modell zerlegen ---

func _take_apart(source: Node3D) -> void:
	var body := source
	while body.get_child_count() == 1:
		body = body.get_child(0)
	var parts := body.get_children()
	var gun_index := _find_gun(parts)
	var arm_start: int = gun_index - 1 - _spec.arm_parts

	for side in 2:
		var first := side * LEG_PARTS
		_build_leg(side, parts.slice(first, first + LEG_PARTS))
	_build_arms(parts.slice(arm_start, gun_index - 1))

	for i in range(LEG_PARTS * 2, parts.size()):
		if i >= arm_start and i <= gun_index:
			continue   # Alte Arme, Armbinde und Waffe weglassen.
		var part: Node3D = parts[i]
		var is_head: bool = _center_height(part) > _spec.neck
		_move_part(part, _head if is_head else _torso)


func _find_gun(parts: Array) -> int:
	var best := -1
	for i in parts.size():
		if parts[i].get_child_count() > 0 \
				and parts[i].position.distance_to(_spec.gun) < 0.02:
			best = i
	assert(best > 0, "Waffe im Modell nicht gefunden")
	return best


func _center_height(part: Node3D) -> float:
	if part is MeshInstance3D:
		return (part.transform * part.mesh.get_aabb().get_center()).y
	return part.position.y


func _build_leg(side: int, parts: Array) -> void:
	var cloth: Material = parts[2].get_active_material(0)
	var length: float = (_spec.hip.y - _spec.ankle.y) * 0.54
	var leg := Limb.create(Vector2(length, length), _spec.leg_radii, cloth, cloth)
	_space.add_child(leg)
	_legs.append(leg)
	# Seite 0 liegt im Modell bei -X.
	var mirror := Vector3(-1 if side == 0 else 1, 1, 1)
	var boot := _pivot(_space, _spec.ankle * mirror)
	_move_part(parts[0], boot)
	_move_part(parts[1], boot)
	_boots.append(boot)
	var pad: MeshInstance3D = parts[5]
	var knee := _pivot(_space, Vector3(pad.position.x, pad.position.y, pad.position.z - _spec.leg_radii[1] * 0.9))
	_move_part(pad, knee)
	_knees.append(knee)


func _build_arms(parts: Array) -> void:
	sleeve_material = parts[0].get_active_material(0)
	var lower: Material = parts[_spec.lower_arm].get_active_material(0)
	for side in 2:
		var arm := Limb.create(_spec.arm, _spec.arm_radii, sleeve_material, lower)
		_space.add_child(arm)
		_arms.append(arm)
		var hand: Node3D = parts[_spec.hands[side]]
		hand.owner = null
		hand.get_parent().remove_child(hand)
		_space.add_child(hand)
		_hands.append(hand)
	glove_material = (_hands[0].get_child(0) as MeshInstance3D).get_active_material(0)


func _pivot(parent: Node3D, pos: Vector3) -> Node3D:
	var node := Node3D.new()
	node.position = pos
	parent.add_child(node)
	return node


## Haengt ein Teil um, ohne dass es seinen Platz im Modell-Raum verlaesst.
func _move_part(part: Node3D, target: Node3D) -> void:
	var offset := target.position
	var up := target.get_parent()
	while up != _space:
		offset += up.position
		up = up.get_parent()
	var place := part.transform
	part.owner = null
	part.get_parent().remove_child(part)
	target.add_child(part)
	place.origin -= offset
	part.transform = place


# --- Bewegen ---

func animate(delta: float) -> void:
	var speed := Vector2(local_velocity.x, local_velocity.z).length()
	_run = lerpf(_run, clampf(speed / Player.SPRINT_SPEED, 0.0, 1.0), 1.0 - exp(-10.0 * delta))
	_air = move_toward(_air, 0.0 if grounded else 1.0, delta * 6.0)
	if grounded and not _was_grounded:
		_squash = 1.0   # Beim Landen kurz in die Knie gehen.
	_was_grounded = grounded
	_squash = move_toward(_squash, 0.0, delta * 5.0)
	_recoil = move_toward(_recoil, 0.0, delta * 9.0)
	_aim = move_toward(_aim, 1.0 if aiming and reload < 0.0 else 0.0, delta * 7.0)

	var gun_high := sprinting and not aiming and reload < 0.0
	_sprint = move_toward(_sprint, 1.0 if gun_high else 0.0, delta * 6.0)

	var height := _animate_legs(delta, speed)
	_animate_torso(height)
	gun.visible = not knife_out and not grenade_out
	knife.visible = knife_out and not grenade_out and (throwing < 0.4 or throwing > 0.9)
	grenade.visible = grenade_out and throwing < 0.4
	if knife_out or grenade_out:
		_pose_knife()
	else:
		_pose_gun()


func _animate_legs(delta: float, speed: float) -> float:
	var leg_length: float = _spec.hip.y - _spec.ankle.y
	var stride := leg_length * lerpf(0.25, 0.62, _run)
	_phase = fmod(_phase + delta * speed * 1.05 / stride, TAU)
	var direction := Vector3.ZERO
	if speed > 0.1:
		direction = Vector3(-local_velocity.x, 0, -local_velocity.z) / speed
	var moving := clampf(speed / 1.5, 0.0, 1.0) * (1.0 - _air)
	var bob := absf(sin(_phase)) * 0.06 * _run * (1.0 - _air)
	var height := bob - 0.05 * _run - 0.16 * _squash * leg_length

	for side in 2:
		var x := -1.0 if side == 0 else 1.0
		var step := _phase + (0.0 if side == 0 else PI)
		var lift := maxf(0.0, -sin(step))
		var rest := Vector3(_spec.ankle.x * x, _spec.ankle.y, _spec.ankle.z)
		var ground := rest + direction * cos(step) * stride * moving
		ground.y += lift * moving * leg_length * lerpf(0.15, 0.5, _run)
		# In der Luft: ein Bein angezogen, das andere etwas nach hinten.
		var jump := rest + Vector3(0, leg_length * (0.42 if side == 0 else 0.2), 0.12 if side == 0 else -0.22)
		var foot := ground.lerp(jump, _air)
		var hip := Vector3(_spec.hip.x * x, _spec.hip.y + height, 0)
		_legs[side].pose(hip, foot, Vector3(0.15 * x, 0, 1))
		_boots[side].position = foot
		_boots[side].rotation.x = lift * moving * lerpf(0.3, 0.9, _run) + _air * 0.5
		_knees[side].position = _legs[side].middle
	return height


func _animate_torso(height: float) -> void:
	_torso.position.y = _spec.hip.y + height
	var lean := _run * (0.28 if sprinting else 0.12) * (1.0 - _aim * 0.6) + _squash * 0.15
	# Beim Rueckwaertslaufen nach hinten lehnen.
	if local_velocity.z > 0.5:
		lean *= -0.4
	_torso.rotation = Vector3(lean - _recoil * 0.04, sin(_phase) * 0.1 * _run * (1.0 - _aim), 0)
	_head.rotation = Vector3(-pitch * 0.75 - _torso.rotation.x, -_torso.rotation.y, 0)
	# Beim Zielen den Kopf zur Waffe neigen.
	_head.rotation.z = -0.1 * _aim


func _shoulder(side: int) -> Vector3:
	var x := -1.0 if side == 0 else 1.0
	var place := Vector3(_spec.shoulder.x * x, _spec.shoulder.y - _spec.hip.y, 0)
	return _torso.transform * place


func _set_hand(side: int, target: Vector3) -> void:
	var x := -1.0 if side == 0 else 1.0
	_arms[side].pose(_shoulder(side), target, Vector3(0.9 * x, -1.0, -0.35))
	_hands[side].position = target
	var direction := (_arms[side].end - _arms[side].middle).normalized()
	_hands[side].basis = Basis(Quaternion(Vector3.BACK, direction))


func _pose_gun() -> void:
	# Gesenkt: Waffe schraeg vor der Brust.
	var low := 0.45
	var ready := Transform3D(
			Basis(Vector3.UP, PI + 0.65) * Basis(Vector3.RIGHT, -low),
			Vector3(-0.1, _spec.shoulder.y - 0.27, 0.3 + _spec.arm_radii[0] * 0.8))
	ready.origin.y += _torso.position.y - _spec.hip.y
	ready.origin.x += sin(_phase) * 0.03 * _run

	# Beim Sprinten: Waffe senkrecht hochgehalten wie ein Schwert, der Lauf zeigt zum Himmel.
	var high := Transform3D(
			Basis(Vector3.BACK, 0.12) * Basis(Vector3.RIGHT, -1.4) * Basis(Vector3.UP, PI),
			Vector3(-_spec.shoulder.x * 0.6, _spec.shoulder.y - 0.24, 0.26 + _spec.arm_radii[0]))
	high.origin.y += _torso.position.y - _spec.hip.y + absf(sin(_phase)) * 0.04
	high.origin.x += sin(_phase) * 0.04
	ready = ready.interpolate_with(high, smoothstep(0.0, 1.0, _sprint))

	# Gezielt: Das Visier sitzt genau vor dem Auge und folgt dem Blick.
	var look := Basis(Vector3.RIGHT, -pitch) * Basis(Vector3.UP, PI)
	var eye: Vector3 = _torso.transform * (_head.transform * (_spec.eye
			- Vector3(0, _spec.neck, 0)))
	var aimed := Transform3D(look, eye - look.z * 0.3 - look * (gun.sight * _spec.scale))

	var hold := ready.interpolate_with(aimed, smoothstep(0.0, 1.0, _aim))
	hold.origin += hold.basis.z * _recoil * 0.07
	var left := gun.fore
	gun.magazine.visible = true
	gun.magazine.position = gun.magazine_home
	if reload >= 0.0:
		hold.basis = hold.basis * Basis(Vector3.BACK, 0.5 * sin(reload * PI))
		left = _animate_magazine()
	gun.transform = Transform3D(hold.basis.scaled_local(Vector3.ONE * _spec.scale), hold.origin)
	_set_hand(0, gun.transform * gun.grip)
	_set_hand(1, gun.transform * left)


## Nachladen: Magazin raus, neues rein, durchladen. Gibt den Platz der linken Hand zurueck.
func _animate_magazine() -> Vector3:
	return pose_magazine(gun, reload)


## Auch die Ich-Perspektive benutzt diesen Ablauf.
static func pose_magazine(weapon: WeaponModel, progress: float) -> Vector3:
	var out := smoothstep(0.12, 0.35, progress) - smoothstep(0.5, 0.72, progress)
	weapon.magazine.position = weapon.magazine_home + Vector3(-0.04, -0.34, 0.03) * out
	weapon.magazine.visible = progress < 0.36 or progress > 0.48
	var reach := smoothstep(0.0, 0.12, progress) - smoothstep(0.75, 0.95, progress)
	var at_magazine := weapon.magazine.position + Vector3(0, -0.1, 0)
	return weapon.fore.lerp(at_magazine, reach)


func _pose_knife() -> void:
	var y: float = _spec.shoulder.y + _torso.position.y - _spec.hip.y
	var x: float = _spec.shoulder.x
	var swing := sin(_phase) * 0.18 * _run
	var rest := Vector3(-x - 0.02, y - 0.33, 0.3 - swing)
	var back := Vector3(-x - 0.12, y + 0.32, -0.12)
	var front := Vector3(-x * 0.4, y + 0.05, 0.62)
	var raised := Vector3(-x - 0.05, y + 0.12, 0.2)
	var hand := rest.lerp(raised, _aim)
	if throwing >= 0.0:
		if throwing < 0.3:
			hand = hand.lerp(back, smoothstep(0.0, 0.3, throwing))
		elif throwing < 0.5:
			hand = back.lerp(front, smoothstep(0.3, 0.5, throwing))
		else:
			hand = front.lerp(rest, smoothstep(0.5, 1.0, throwing))
	_set_hand(0, hand)
	var left := Vector3(x + 0.04, y - 0.38, 0.22 + swing)
	_set_hand(1, left.lerp(Vector3(x * 0.5, y - 0.02, 0.45), _aim))
	var look := Basis(Vector3.RIGHT, -pitch) * Basis(Vector3.UP, PI)
	knife.transform = Transform3D(look.scaled(Vector3.ONE * 1.4), hand + Vector3(0, 0.03, 0.08))
	grenade.position = hand + Vector3(0, 0.08, 0.05)
