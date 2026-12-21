class_name FirstPerson
extends Node3D
## Arme und Waffe in der Ich-Perspektive. Haengt an der Kamera, nur der eigene Spieler sieht es.

const HIP := Vector3(0.2, -0.2, -0.42)      # Waffe an der Huefte
const KNIFE_HIP := Vector3(0.24, -0.17, -0.45)
const SPRINT := Vector3(0.2, -0.24, -0.5)    # Hochgehalten beim Sprinten
const EYE_DISTANCE := 0.24                  # Abstand vom Auge zum Visier

var gun: WeaponModel
var knife: WeaponModel
var grenade: Node3D

var _arms: Array[Limb] = []
var _hands: Array[MeshInstance3D] = []
var _time := 0.0


func setup(weapon: String, sleeve: Material, glove: Material) -> void:
	gun = WeaponModel.build(weapon, 0.003)
	knife = WeaponModel.build("knife", 0.003)
	add_child(gun)
	add_child(knife)
	grenade = WeaponModel.grenade(0.06)
	add_child(grenade)
	for side in 2:
		var arm := Limb.create(Vector2(0.3, 0.32), [0.06, 0.05, 0.042], sleeve, sleeve)
		add_child(arm)
		_arms.append(arm)
		var ball := SphereMesh.new()
		ball.radius = 0.048
		ball.height = 0.1
		var hand := MeshInstance3D.new()
		hand.mesh = ball
		hand.material_override = glove
		add_child(hand)
		_hands.append(hand)


func muzzle_position() -> Vector3:
	return gun.to_global(gun.muzzle)


## aim, recoil, sprint: 0 bis 1. reload, throwing: 0 bis 1 oder -1.
func animate(delta: float, speed: float, aim: float, recoil: float,
		knife_out: bool, reload: float, throwing: float, sprint := 0.0,
		grenade_out := false) -> void:
	_time += delta * (2.0 + speed * 1.6)
	var sway := Vector3(sin(_time) * 0.012, -absf(cos(_time)) * 0.012, 0) \
			* clampf(speed / 5.0, 0.12, 1.4) * (1.0 - aim * 0.9)
	gun.visible = not knife_out and not grenade_out
	knife.visible = knife_out and not grenade_out and (throwing < 0.4 or throwing > 0.9)
	grenade.visible = grenade_out and throwing < 0.4
	if knife_out or grenade_out:
		_pose_knife(sway, throwing)
		return

	var blend := smoothstep(0.0, 1.0, aim)
	var place := HIP.lerp(Vector3(0, 0, -EYE_DISTANCE) - gun.sight, blend) + sway
	place.z += recoil * lerpf(0.06, 0.025, blend)
	gun.position = place
	gun.rotation = Vector3(recoil * lerpf(0.07, 0.012, blend), 0.06 * (1.0 - blend), 0)
	# Beim Sprinten zeigt der Lauf nach oben, wie ein hochgehaltenes Schwert.
	var up := smoothstep(0.0, 1.0, sprint)
	gun.position = gun.position.lerp(SPRINT + sway * 2.0, up)
	gun.rotation = gun.rotation.lerp(Vector3(1.25, 0.0, 0.12), up)
	gun.magazine.position = gun.magazine_home
	gun.magazine.visible = true
	var left := gun.fore
	if reload >= 0.0:
		var tilt := sin(reload * PI)
		gun.rotation += Vector3(0.35, 0.25, 0.5) * tilt
		gun.position += Vector3(-0.12, 0.13, -0.12) * tilt
		left = Figure.pose_magazine(gun, reload)
	_set_arm(0, gun.transform * gun.grip)
	_set_arm(1, gun.transform * left)


func _pose_knife(sway: Vector3, throwing: float) -> void:
	var place := KNIFE_HIP + sway
	var tilt := 0.35
	if throwing >= 0.0:
		var back := Vector3(0.3, 0.06, -0.3)
		var front := Vector3(0.05, -0.08, -0.75)
		if throwing < 0.3:
			place = place.lerp(back, smoothstep(0.0, 0.3, throwing))
			tilt = lerpf(0.35, 1.2, throwing / 0.3)
		elif throwing < 0.5:
			place = back.lerp(front, smoothstep(0.3, 0.5, throwing))
			tilt = -0.3
		else:
			place = front.lerp(place, smoothstep(0.5, 1.0, throwing))
	knife.position = place
	knife.rotation = Vector3(tilt, 0.15, 0)
	grenade.position = place + Vector3(0, 0.05, -0.02)
	_set_arm(0, knife.transform * knife.grip)
	_set_arm(1, Vector3(-0.28, -0.34, -0.38) + sway)


func _set_arm(side: int, target: Vector3) -> void:
	var x := 1.0 if side == 0 else -1.0
	_arms[side].pose(Vector3(0.3 * x, -0.42, 0.12), target, Vector3(x, -1, 0))
	_hands[side].position = target
