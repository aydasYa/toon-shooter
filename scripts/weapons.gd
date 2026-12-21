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
		"speed": 220.0, "gravity": 9.8,
	},
	"rocket": {
		"name": "ROCKETS", "damage": 110, "heli_damage": 80, "gap": 0.4,
		"speed": 55.0, "gravity": 0.0,
	},
}
