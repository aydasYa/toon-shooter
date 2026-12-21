class_name GameMap
extends Node3D
## Grundlage fuer alle Karten. Eine neue Karte erbt hiervon, setzt diese Werte und
## baut in _ready() ihre Landschaft. Danach in world.gd bei MAPS eintragen.

var size := 160.0                          # Kantenlaenge in Metern
var blue_spawns: Array[Vector3] = []
var red_spawns: Array[Vector3] = []
var bot_spawns: Array[Vector3] = []
var heli_spots: Array[Vector3] = []        # Genau zwei: Heli1 und Heli2
var bot_area := Vector2(30, 30)            # So weit laufen Bots von der Mitte weg (x, z).
var walk_area := AABB()                    # Nur hier Wege berechnen. Leer = ueberall.
var camera_from := Vector3(24, 14, 30)     # Blick im Hauptmenue
var camera_to := Vector3.ZERO
