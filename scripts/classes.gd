class_name Classes
## Die drei Klassen. Die Werte der Waffen stehen in weapons.gd.
##
## hp     = Leben
## speed  = Lauftempo (1.0 ist normal)
## weapon = Hauptwaffe, Name aus weapons.gd

const SOLDIER := 0
const SNIPER := 1
const GUNNER := 2

const BLUE := 0
const RED := 1
const NO_TEAM := -1   # Uebungsgegner: Jeder darf auf sie schiessen.
const TEAM_NAMES: Array[String] = ["North Guard", "Storm Legion"]

const LIST: Array[Dictionary] = [
	{ "name": "Soldier", "model": "soldier", "hp": 100, "speed": 1.0, "weapon": "rifle" },
	{ "name": "Sniper", "model": "sniper", "hp": 80, "speed": 1.05, "weapon": "sniper" },
	{ "name": "Gunner", "model": "gunner", "hp": 150, "speed": 0.8, "weapon": "mg" },
]


static func load_model(class_id: int, team: int) -> Node3D:
	var side := "blue" if team == BLUE else "red"
	var scene: PackedScene = load("res://models/%s_%s.glb" % [LIST[class_id].model, side])
	return scene.instantiate()
