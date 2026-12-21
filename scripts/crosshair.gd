class_name Crosshair
extends Control
## Fadenkreuz und Hitmarker, selbst gezeichnet.
## Zu Fuss:         kleiner Punkt, bei jedem Schuss pulsiert ein Ring darum.
## Im Hubschrauber: Punkt mit Kreuz (dorthin zielst du) und Ring mit Kreuz (dorthin zeigt
##                  die Waffe). Liegen beide uebereinander, trifft der Schuss genau dort.
## Treffer:         kurzes X, beim Eliminieren rot und groesser.

const LINE := Color.WHITE
const SHADOW := Color(0.08, 0.08, 0.11, 0.75)
const READY := Color("7dff9a")
const OUT := Color("ff3b30")
const PULSE_SECONDS := 0.28
const HIT_SECONDS := 0.25
const LOCK_PIXELS := 9.0          # Naeher als das gilt als "liegt uebereinander".

var show_dot := true
var heli_mode := false
var ring_offset := Vector2.ZERO   # Abstand des Rings von der Bildmitte
var ring_radius := 0.0            # Streuung der Waffe in Bildpunkten
var locked := false

var _pulses: Array[float] = []    # Alter der Ringe, jeder Schuss startet einen neuen.
var _hit_age := 10.0
var _hit_out := false


func pulse() -> void:
	_pulses.append(0.0)


func hit(out: bool) -> void:
	# Ein normaler Treffer darf das rote X vom Eliminieren nicht sofort ueberdecken.
	if _hit_out and _hit_age < HIT_SECONDS and not out:
		return
	_hit_age = 0.0
	_hit_out = out


func _process(delta: float) -> void:
	_hit_age += delta
	for i in _pulses.size():
		_pulses[i] += delta
	_pulses = _pulses.filter(func(age: float) -> bool: return age < PULSE_SECONDS)
	locked = heli_mode and ring_offset.length() < LOCK_PIXELS
	queue_redraw()


func _draw() -> void:
	var center := size / 2.0
	if heli_mode:
		_draw_heli(center)
	elif show_dot:
		for age in _pulses:
			var progress := age / PULSE_SECONDS
			var color := Color(LINE, 1.0 - progress)
			draw_arc(center, lerpf(5.0, 21.0, sqrt(progress)), 0.0, TAU, 40, color, 2.5, true)
		_dot(center, 2.6, LINE)
	if _hit_age < HIT_SECONDS:
		_draw_hit(_ring_center(center) if heli_mode else center)   # Dort, wo der Schuss landet.


func _draw_heli(center: Vector2) -> void:
	var color := READY if locked else LINE
	# Mitte: Punkt mit kleinem Kreuz
	_cross(center, 6.0, 13.0, color)
	_dot(center, 2.6, color)
	# Waffe: grosser Ring mit eigenem Kreuz, bleibt immer im Bild.
	var ring := _ring_center(center)
	var radius := maxf(26.0, ring_radius)
	draw_arc(ring, radius, 0.0, TAU, 72, SHADOW, 5.0, true)
	draw_arc(ring, radius, 0.0, TAU, 72, color, 2.2, true)
	_cross(ring, radius - 6.0, radius + 8.0, color)


func _ring_center(center: Vector2) -> Vector2:
	var edge := center - Vector2.ONE * 40.0
	return center + ring_offset.clamp(-edge, edge)


func _draw_hit(center: Vector2) -> void:
	var progress := _hit_age / HIT_SECONDS
	var grow := (1.35 if _hit_out else 1.0) * lerpf(1.25, 1.0, minf(progress * 4.0, 1.0))
	var fade := 1.0 - progress * progress
	var color := Color(OUT if _hit_out else LINE, fade)
	for corner: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var from := center + corner * 7.0 * grow
		var to := center + corner * 15.0 * grow
		draw_line(from, to, Color(SHADOW, SHADOW.a * fade), 6.0, true)
		draw_line(from, to, color, 3.0, true)


func _cross(center: Vector2, from: float, to: float, color: Color) -> void:
	for side: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		draw_line(center + side * from, center + side * to, SHADOW, 4.5, true)
		draw_line(center + side * from, center + side * to, color, 2.0, true)


func _dot(center: Vector2, radius: float, color: Color) -> void:
	draw_circle(center, radius + 1.6, SHADOW, true, -1.0, true)
	draw_circle(center, radius, color, true, -1.0, true)
