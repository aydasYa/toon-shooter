class_name HeliFlight
extends Node
## Die Flugphysik des Hubschraubers, bewusst einfach und comichaft.
##
## So funktioniert es:
## 1. Der Rotor hebt genau so stark, wie die Schwerkraft zieht. Darum schwebt er von selbst.
## 2. Die Steuerung neigt den Hubschrauber. Je staerker die Neigung, desto mehr zieht er dorthin.
## 3. Luftwiderstand bremst. Laesst man los, gleitet er weiter und wird langsam langsamer.
## 4. Nase und Bordwaffe folgen der Maus wie an einer Feder: erst traege, dann zuegig.
##
## Alle Werte unten kannst du im Inspector aendern (scenes/helicopter.tscn, Knoten "Flight").
## Hier wird nur gerechnet. Bewegt wird der Hubschrauber in helicopter.gd.

const GRAVITY := 9.8
const DISPLAY_MASS := 1200.0      # Nur fuer die Anzeige der Kraefte in kN.

@export_group("Speed")
@export var max_forward_speed := 24.0
@export var max_backward_speed := 14.0
@export var max_sideways_speed := 17.0
@export var forward_acceleration := 18.0
@export var backward_acceleration := 13.0
@export var sideways_acceleration := 15.0
@export var horizontal_drag := 0.6         ## Hoeher = weniger Schwung nach dem Loslassen
@export var braking_strength := 2.2

@export_group("Lift")
@export var lift_strength := 15.0          ## Wie kraeftig der Rotor hebt und senkt
@export var max_climb_speed := 10.0
@export var max_descent_speed := 9.0
@export var vertical_drag := 0.15
@export var hover_stability := 3.0         ## Hoeher = bleibt schneller auf der Hoehe stehen
@export var rotor_spool_seconds := 1.0
@export var landing_bounce_strength := 0.28

@export_group("Rotation")
@export var max_pitch_angle := 0.32        ## Neigung vor/zurueck in Radiant (0.32 = 18 Grad)
@export var max_roll_angle := 0.36
@export var tilt_stiffness := 42.0         ## Wie schnell er sich neigt
@export var yaw_rotation_speed := 1.7      ## Hoechstes Drehtempo in Radiant pro Sekunde
@export var angular_acceleration := 9.0
@export var angular_damping := 8.5         ## Niedriger = schwingt staerker nach
@export var aim_follow := 3.4              ## Wie stark Nase und Waffe der Maus nachziehen

# Eingaben, setzt helicopter.gd
var stick := Vector2.ZERO        # x = rechts, y = zurueck
var lift_input := 0.0            # -1 bis 1
var brake := false
var engine_on := false
var aim_yaw := 0.0               # Dorthin zeigt die Maus.
var aim_pitch := 0.0
var sensitivity := 1.0

# Zustand
var rotor_power := 0.0
var collective := 0.0
var tilt := Vector2.ZERO         # x = Rolle nach rechts, y = Nase hoch
var yaw_rate := 0.0
var gun_pitch := 0.0             # Hoehe der Bordwaffe, zieht der Maus nach.
var lift := 0.0                  # Letzte Hubkraft und Bremskraft, fuer die Anzeige
var drag := 0.0

var _tilt_rate := Vector2.ZERO
var _gun_rate := 0.0


func reset() -> void:
	stick = Vector2.ZERO
	lift_input = 0.0
	brake = false
	engine_on = false
	rotor_power = 0.0
	settle(0.0, 0.0)


## Alles beruhigen, zum Beispiel beim Einsteigen.
func settle(yaw: float, pitch: float) -> void:
	collective = 0.0
	tilt = Vector2.ZERO
	_tilt_rate = Vector2.ZERO
	yaw_rate = 0.0
	_gun_rate = 0.0
	aim_yaw = yaw
	aim_pitch = pitch
	gun_pitch = pitch


## Rechnet einen Schritt weiter und gibt die neue Geschwindigkeit zurueck.
func next_velocity(delta: float, velocity: Vector3, yaw: float, on_floor: bool) -> Vector3:
	rotor_power = move_toward(rotor_power, 1.0 if engine_on else 0.0, delta / rotor_spool_seconds)
	_update_tilt(delta, on_floor)
	var local := velocity.rotated(Vector3.UP, -yaw)
	var acceleration := _horizontal(local, on_floor)
	acceleration.y = _vertical(delta, velocity.y)
	local += acceleration * delta
	if not engine_on:
		local.y = maxf(local.y, -6.0)   # Ohne Pilot sinkt er langsam zu Boden.
	return local.rotated(Vector3.UP, yaw)


## Dreht Nase und Waffe in Richtung Maus und gibt den neuen Winkel zurueck.
func next_yaw(delta: float, yaw: float) -> float:
	yaw_rate = _follow(delta, yaw_rate, angle_difference(yaw, aim_yaw))
	_gun_rate = _follow(delta, _gun_rate, aim_pitch - gun_pitch)
	gun_pitch += _gun_rate * delta
	return yaw + yaw_rate * delta


func _follow(delta: float, rate: float, error: float) -> float:
	var limit := yaw_rotation_speed * sensitivity
	var wanted := clampf(error * aim_follow * sensitivity, -limit, limit)
	var change := (wanted - rate) * angular_damping * sensitivity
	var strongest := angular_acceleration * sensitivity
	return rate + clampf(change, -strongest, strongest) * delta


## Eine Feder zieht zur gewuenschten Neigung. Sie schwingt ein kleines Stueck ueber.
func _update_tilt(delta: float, on_floor: bool) -> void:
	var wanted := Vector2(stick.x * max_roll_angle, stick.y * max_pitch_angle) * rotor_power
	if on_floor:
		wanted *= 0.25   # Am Boden kaum neigen, sonst schlagen die Rotoren auf.
	_tilt_rate += ((wanted - tilt) * tilt_stiffness - _tilt_rate * angular_damping) * delta
	tilt += _tilt_rate * delta


func _horizontal(local: Vector3, on_floor: bool) -> Vector3:
	var side := tilt.x / max_roll_angle * sideways_acceleration
	var ahead := tilt.y / max_pitch_angle
	ahead *= forward_acceleration if ahead < 0.0 else backward_acceleration
	var extra := braking_strength if brake else 0.0
	if on_floor:
		extra += 4.0   # Kufen reiben am Boden.
	var top_z := max_forward_speed if local.z < 0.0 else max_backward_speed
	var push_z := forward_acceleration if local.z < 0.0 else backward_acceleration
	var drag_x := _drag(local.x, sideways_acceleration, max_sideways_speed, extra)
	var drag_z := _drag(local.z, push_z, top_z, extra)
	drag = Vector2(drag_x, drag_z).length()
	return Vector3(side - drag_x, 0.0, ahead - drag_z)


## Widerstand waechst mit dem Tempo, bei hohem Tempo mit dem Quadrat.
## Er ist so berechnet, dass bei voller Neigung genau das Hoechsttempo herauskommt.
func _drag(speed: float, push: float, top_speed: float, extra: float) -> float:
	var square := maxf(0.0, push - horizontal_drag * top_speed) / (top_speed * top_speed)
	return speed * (horizontal_drag + extra) + speed * absf(speed) * square


func _vertical(delta: float, speed: float) -> float:
	collective = lerpf(collective, lift_input, 1.0 - exp(-6.0 * delta))
	var wanted := collective * (max_climb_speed if collective > 0.0 else max_descent_speed)
	var correction := clampf((wanted - speed) * hover_stability, -lift_strength, lift_strength)
	lift = rotor_power * maxf(0.0, GRAVITY + correction)
	return lift - GRAVITY - speed * vertical_drag


func debug_text(velocity: Vector3, yaw: float) -> String:
	var local := velocity.rotated(Vector3.UP, -yaw)
	return "\n".join(PackedStringArray([
		"FLIGHT DEBUG (F3)",
		"velocity   %5.1f %5.1f %5.1f m/s" % [velocity.x, velocity.y, velocity.z],
		"forward    %5.1f   sideways %5.1f   vertical %5.1f" % [-local.z, local.x, velocity.y],
		"pitch %4.0f   roll %4.0f   yaw %4.0f deg" % [
			rad_to_deg(tilt.y), rad_to_deg(tilt.x), rad_to_deg(wrapf(yaw, -PI, PI))],
		"rotor %3.0f %%   lift %4.1f kN   drag %4.1f kN" % [
			rotor_power * 100.0, lift * DISPLAY_MASS / 1000.0, drag * DISPLAY_MASS / 1000.0],
		"input   move %4.1f %4.1f   lift %4.1f   brake %s" % [
			stick.x, -stick.y, lift_input, "on" if brake else "off"],
	]))
