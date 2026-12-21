extends Node
## Netzwerk: Verbindung aufbauen und trennen.
## Host   = ein Spieler, dessen PC gleichzeitig der Server (der Chef) ist.
## Client = alle anderen, die sich mit dem Host verbinden.

var port := 7777          # Die "Tuernummer" am PC des Hosts.
const MAX_CLIENTS := 3    # 3 Gaeste + 1 Host = 4 Spieler.

var player_name := "Player"
var class_id := Classes.SOLDIER
var map_id := World.VILLAGE   # Die Karte sucht der Host aus.
var test_mode := false   # Nur fuer den automatischen Test (Ordner tests).


func host() -> Error:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(port, MAX_CLIENTS)
	if error == OK:
		multiplayer.multiplayer_peer = peer
	return error


func join(address: String) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address, port)
	if error == OK:
		multiplayer.multiplayer_peer = peer
	return error


func leave() -> void:
	multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
