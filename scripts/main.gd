extends Node3D
## Startpunkt des Spiels: verbindet Menue, Netzwerk und Spielregeln.

const PLAYER_SCENE := preload("res://scenes/player.tscn")

@onready var players: Node3D = $Players
@onready var spawner: MultiplayerSpawner = $PlayerSpawner
@onready var rules: Rules = $Rules
@onready var ui: GameUI = $UI

var name_tags: NameTags


func _ready() -> void:
	_setup_keys()
	spawner.spawn_function = _create_player
	name_tags = NameTags.new(rules)
	add_child(name_tags)

	ui.host_pressed.connect(_on_host)
	ui.join_pressed.connect(_on_join)
	ui.leave_pressed.connect(_back_to_menu)

	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_back_to_menu)
	multiplayer.server_disconnected.connect(_back_to_menu)
	multiplayer.peer_disconnected.connect(_on_peer_left)

	# Zum Testen: Spiel mit "-- --host" oder "-- --join=127.0.0.1" starten.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			Net.port = arg.trim_prefix("--port=").to_int()
		elif arg == "--host":
			_on_host.call_deferred()
		elif arg.begins_with("--join="):
			_on_join.call_deferred(arg.trim_prefix("--join="))


func _on_host() -> void:
	if Net.host() != OK:
		ui.show_status("Could not start a game. Is one already running on this PC?")
		return
	ui.show_game()
	rules.add_player(1, Net.player_name, Net.class_id)
	rules.world.load_map(Net.map_id)
	rules.world.bake_paths()
	rules.add_bots()


func _on_join(address: String) -> void:
	if Net.join(address) != OK:
		ui.show_status("This address does not work.")
		return
	ui.show_status("Connecting to %s ..." % address)


func _on_connected() -> void:
	ui.show_game()
	rules.register.rpc_id(1, Net.player_name, Net.class_id)


func _on_peer_left(id: int) -> void:
	if multiplayer.is_server():
		rules.remove_player(id)


func _back_to_menu() -> void:
	Net.leave()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().reload_current_scene.call_deferred()


## Laeuft auf JEDEM PC, sobald der Server einen Spieler erzeugt.
func _create_player(data: Dictionary) -> Node:
	var player: Player = PLAYER_SCENE.instantiate()
	player.name = str(data.id)
	player.position = data.position
	player.sync_position = data.position
	player.class_id = data.class_id
	player.team = data.team
	player.is_dummy = data.id < 0
	# Jeder darf nur seine eigene Figur steuern. Uebungsgegner gehoeren dem Server (1).
	player.set_multiplayer_authority(1 if player.is_dummy else data.id)
	return player


func _setup_keys() -> void:
	var keys := {
		"forward": KEY_W, "back": KEY_S, "left": KEY_A, "right": KEY_D,
		"jump": KEY_SPACE, "sprint": KEY_SHIFT, "camera": KEY_V, "pause": KEY_ESCAPE,
		"use": KEY_E, "down": KEY_SHIFT, "reload": KEY_R,
		"brake": KEY_CTRL, "yaw_left": KEY_LEFT, "yaw_right": KEY_RIGHT, "debug": KEY_F3,
		"switch": KEY_Q, "weapon_1": KEY_1, "weapon_2": KEY_2, "grenade": KEY_G,
	}
	for action: String in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var event := InputEventKey.new()
		event.physical_keycode = keys[action]
		InputMap.action_add_event(action, event)
	var buttons := { "shoot": MOUSE_BUTTON_LEFT, "aim": MOUSE_BUTTON_RIGHT }
	for action: String in buttons:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var click := InputEventMouseButton.new()
		click.button_index = buttons[action]
		InputMap.action_add_event(action, click)
