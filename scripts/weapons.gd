class_name Weapons
## Alle Waffen und Geschosse. Hier kannst du Werte aendern und ausprobieren.
##
## damage      = Schaden am Koerper, am Kopf doppelt
## heli_damage = Schaden an einem Hubschrauber
## gap         = Sekunden zwischen zwei Schuessen
## reload      = Sekunden zum Nachladen
## speed       = Tempo des Geschosses in Metern pro Sekunde
## gravity     = wie stark es faellt ("Bullet Drop"), 9.8 ist echt
## zoom_fov    = Sichtwinkel beim Zielen (kleiner = naeher dran)
## spread      = Streuung in Grad, hoeher = ungenauer
## radius      = Umkreis der Explosion in Metern
## hp_share    = Schaden als Anteil am vollen Leben, statt "damage"
## spread_per_meter = So weit (in Metern) landen die Granaten pro Meter Wurfweite von der Mitte weg

const MAGAZINE := 18
const MAX_RANGE := 250.0

const DATA := {
	"rifle": {
		"name": "RIFLE", "damage": 20, "heli_damage": 10, "gap": 0.15, "reload": 1.6,
		"speed": 160.0, "gravity": 9.8, "zoom_fov": 50.0,
	},
	"sniper": {
		"name": "SNIPER RIFLE", "damage": 60, "heli_damage": 25, "gap": 1.1, "reload": 2.4,
		"speed": 260.0, "gravity": 9.8, "zoom_fov": 18.0,
	},
	"mg": {
		"name": "MACHINE GUN", "damage": 12, "heli_damage": 8, "gap": 0.08, "reload": 2.8,
		"speed": 150.0, "gravity": 9.8, "zoom_fov": 58.0,
	},
	"knife": {
		"name": "THROWING KNIFE", "damage": 55, "heli_damage": 2, "gap": 0.7,
		"speed": 30.0, "gravity": 12.0, "zoom_fov": 65.0,
	},
	"minigun": {
		"name": "MINIGUN", "damage": 15, "heli_damage": 10, "gap": 0.1,
		"speed": 220.0, "gravity": 9.8, "spread": 2.4,
	},
	"rocket": {
		"name": "ROCKETS", "damage": 110, "heli_damage": 80, "gap": 0.4,
		"speed": 55.0, "gravity": 0.0, "radius": 5.0,
	},
	"grenade": {
		"name": "GRENADES", "hp_share": 2.0 / 6.0,
		"speed": 24.0, "gravity": 14.0, "spread_per_meter": 0.09, "radius": 3.5,
	},
}


## Zufaellige Abweichung. Die meisten Schuesse liegen nahe der Mitte.
static func scatter(direction: Vector3, degrees: float) -> Vector3:
	var up := Vector3.RIGHT if absf(direction.y) > 0.99 else Vector3.UP
	var side := direction.cross(up).normalized().rotated(direction, randf() * TAU)
	return direction.rotated(side, deg_to_rad(randf() * degrees))


## Drei Wurfrichtungen auf einmal. Die Granaten landen als Dreieck um das Ziel herum,
## und das Dreieck wird umso groesser, je weiter der Wurf geht.
static func grenade_throw(from: Vector3, target: Vector3) -> Array[Vector3]:
	var data: Dictionary = DATA["grenade"]
	var flat := Vector3(target.x - from.x, 0.0, target.z - from.z)
	# Weiter kann niemand werfen. Dann landen sie so weit wie moeglich in dieser Richtung.
	var reach: float = 0.88 * data.speed * data.speed / data.gravity
	if flat.length() > reach:
		target = from + flat.normalized() * reach + Vector3.DOWN * 1.5
		flat = flat.normalized() * reach
	var directions: Array[Vector3] = []
	var turn := randf() * TAU
	for i in 3:
		var offset := Vector3.FORWARD.rotated(Vector3.UP, turn + TAU * i / 3.0)
		var landing: Vector3 = target + offset * flat.length() * data.spread_per_meter
		directions.append(throw_direction(from, landing, data.speed, data.gravity))
	return directions


## In welche Richtung muss man werfen, damit der Bogen genau am Ziel endet?
static func throw_direction(from: Vector3, target: Vector3, speed: float, gravity: float) -> Vector3:
	var flat := Vector3(target.x - from.x, 0.0, target.z - from.z)
	var way := flat.length()
	if way < 0.5:
		return from.direction_to(target)
	var square := speed * speed
	var root := square * square - gravity * (gravity * way * way + 2.0 * (target.y - from.y) * square)
	# Zu weit weg? Dann so weit wie moeglich, also schraeg nach oben (45 Grad).
	var slope := 1.0 if root < 0.0 else (square - sqrt(root)) / (gravity * way)
	return (flat / way + Vector3.UP * slope).normalized()
