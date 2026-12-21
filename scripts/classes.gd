class_name Classes
## Die drei Klassen. Hier kannst du Werte aendern und so das Spiel ausbalancieren.
##
## hp       = Leben
## speed    = Lauftempo (1.0 ist normal)
## damage   = Schaden pro Treffer am Koerper, am Kopf doppelt
## gap      = Sekunden zwischen zwei Schuessen
## zoom_fov = Sichtwinkel beim Zielen (kleiner = naeher dran)
## muzzle   = Wo der Schuss aus der Waffe kommt

const SOLDIER := 0
const SNIPER := 1
const GUNNER := 2

const BLUE := 0
const RED := 1
const NO_TEAM := -1   # Uebungsgegner: Jeder darf auf sie schiessen.
const TEAM_NAMES: Array[String] = ["North Guard", "Storm Legion"]

const LIST: Array[Dictionary] = [
	{
		"name": "Soldier", "model": "soldier", "hp": 100, "speed": 1.0,
		"damage": 20, "gap": 0.15, "zoom_fov": 50.0, "muzzle": Vector3(0.1, 1.05, -0.9),
	},
	{
		"name": "Sniper", "model": "sniper", "hp": 80, "speed": 1.05,
		"damage": 60, "gap": 1.1, "zoom_fov": 18.0, "muzzle": Vector3(0.2, 1.1, -1.55),
	},
	{
		"name": "Gunner", "model": "gunner", "hp": 150, "speed": 0.8,
		"damage": 12, "gap": 0.08, "zoom_fov": 58.0, "muzzle": Vector3(0.12, 0.95, -1.2),
	},
]


static func load_model(class_id: int, team: int) -> Node3D:
	var side := "blue" if team == BLUE else "red"
	var scene: PackedScene = load("res://models/%s_%s.glb" % [LIST[class_id].model, side])
	return scene.instantiate()
