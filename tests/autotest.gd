extends Node
## Automatischer Test: Zwei Fenster (Host und Client) spielen kurz gegeneinander.
## Start: tests/run_test.ps1 (startet alle vier Fenster)

var role := "host"
var part := "ground"   # "ground", "heli" oder "weapons". Alle Teile laufen gleichzeitig.
var shots := ""
var failed := 0
var main: Node3D
var rules: Rules
var ui: GameUI


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			role = arg.trim_prefix("--role=")
		elif arg.begins_with("--part="):
			part = arg.trim_prefix("--part=")
		elif arg.begins_with("--shots="):
			shots = arg.trim_prefix("--shots=")
	Net.test_mode = true
	Net.port = { "ground": 7801, "heli": 7802, "weapons": 7803 }[part]   # Eigene Ports, stoert kein echtes Spiel.
	Settings.mouse_sensitivity = 1.0
	Settings.heli_sensitivity = 1.0
	Net.player_name = role
	Net.class_id = Classes.SOLDIER if role == "host" else Classes.GUNNER
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	rules = main.get_node("Rules")
	ui = main.get_node("UI")
	# Sicherheitsnetz: niemals ewig laufen.
	get_tree().create_timer(50.0).timeout.connect(func() -> void:
		print("[%s] FAIL timeout" % role)
		get_tree().quit(2))
	await call("_%s_%s" % [role, part])
	print("[%s %s] FINISHED failed=%d" % [part, role, failed])
	get_tree().quit(1 if failed else 0)


func check(what: String, ok: bool) -> void:
	print("[%s %s] %s %s" % [part, role, "ok  " if ok else "FAIL", what])
	if not ok:
		failed += 1


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func wait_for(condition: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + seconds * 1000.0
	while Time.get_ticks_msec() < end:
		if condition.call():
			return true
		await get_tree().process_frame
	return false


func photo(title: String) -> void:
	if shots.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s_%s_%s.png" % [shots, part, role, title])


func me() -> Player:
	return rules.get_player(multiplayer.get_unique_id())


func human_ids() -> Array:
	return rules.stats.keys().filter(func(id: int) -> bool: return id > 0)


## Dreht die Figur so, dass das Fadenkreuz auf dem Punkt liegt.
func aim_at(target: Vector3) -> void:
	var player := me()
	for i in 4:
		var wanted := player.camera.global_position.direction_to(target)
		player.rotation.y = atan2(-wanted.x, -wanted.z)
		player.head.rotation.x = asin(wanted.y)
		player.head.force_update_transform()
		await get_tree().physics_frame


## Haelt die Schuss-Taste, bis das Ziel raus ist.
func shoot_until_out(target_id: int, seconds: float) -> bool:
	Input.action_press("shoot")
	var end := Time.get_ticks_msec() + seconds * 1000.0
	while Time.get_ticks_msec() < end and rules.stats[target_id].hp > 0:
		await aim_at(rules.get_player(target_id).global_position + Vector3.UP * 1.0)
	Input.action_release("shoot")
	return rules.stats[target_id].hp <= 0


func _host_ground() -> void:
	await photo("1_menu")
	main._on_host()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await wait(0.5)
	# Nach Nummern pruefen: Der Client kann hier schon beigetreten sein.
	var expected := [1, -1, -2, -3]
	print("[host] figures: ", main.players.get_children().map(func(p: Node) -> String: return p.name))
	check("own figure and 3 dummies exist", expected.all(
			func(id: int) -> bool: return rules.get_player(id) != null))
	check("legs found", me()._legs.size() == 2)

	# Laufen mit echter Taste.
	var start := me().position
	Input.action_press("forward")
	await wait(0.6)
	Input.action_release("forward")
	check("walking moves the figure", start.distance_to(me().position) > 1.5)
	check("standing on the ground", me().is_on_floor())

	# Allein: einen Uebungsgegner eliminieren.
	var dummy := rules.get_player(-1)
	me().teleport(dummy.position + Vector3(0.0, 0.1, 5.0))
	await wait(0.2)
	await aim_at(dummy.position + Vector3.UP)
	await photo("2_dummy")
	check("dummy eliminated by shooting", await shoot_until_out(-1, 8.0))
	check("host got a point", rules.stats[1].points == 1)
	await photo("3_eliminated")
	check("dummy comes back", await wait_for(func() -> bool: return rules.stats[-1].hp > 0, 5.0))

	# Bilder von der Ich-Perspektive und vom Sniper.
	var sniper := rules.get_player(-2)
	me().teleport(sniper.position + Vector3(2.0, 0.1, 3.0))
	me()._first_person = true
	me()._apply_camera_mode()
	await wait(0.2)
	await aim_at(sniper.position + Vector3.UP)
	check("own figure hidden in first person", not me().model.visible and me()._hand_gun.visible)
	await photo("5_first_person_sniper")
	me()._first_person = false
	me()._apply_camera_mode()

	# Zu zweit.
	check("client joined", await wait_for(func() -> bool: return human_ids().size() == 2, 20.0))
	var other: int = human_ids().filter(func(id: int) -> bool: return id != 1)[0]
	check("client is in the other team", rules.stats[other].team != rules.stats[1].team)
	me().teleport(Vector3(0, 0.2, 14))
	check("client walks over", await wait_for(func() -> bool:
		return rules.get_player(other).position.distance_to(Vector3(0, 0, 20)) < 1.5, 8.0))
	await aim_at(rules.get_player(other).global_position + Vector3.UP)
	await photo("4_duel")
	check("client eliminated by host", await shoot_until_out(other, 8.0))
	check("client comes back", await wait_for(func() -> bool: return rules.stats[other].hp > 0, 5.0))
	check("client leaves cleanly", await wait_for(func() -> bool: return human_ids().size() == 1, 12.0))


## Der Client fliegt, wir schauen, ob es hier ankommt.
func _host_heli() -> void:
	main._on_host()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	check("client joined", await wait_for(func() -> bool: return human_ids().size() == 2, 20.0))
	var other: int = human_ids().filter(func(id: int) -> bool: return id != 1)[0]
	var heli: Helicopter = main.get_node("World/Heli2")
	check("client is pilot", await wait_for(func() -> bool: return heli.pilot == other, 8.0))
	check("flight arrives at host", await wait_for(func() -> bool: return heli.position.y > 6.0, 6.0))
	check("client leaves cleanly", await wait_for(func() -> bool: return human_ids().size() == 1, 25.0))
	check("helicopter is free again", heli.pilot == 0)


## Der Uebungsgegner laeuft auch hinter Haeuser. Sucht eine Stelle mit freier Sicht auf ihn.
func _free_firing_spot(heli: Helicopter, target: Player) -> Vector3:
	var best := target.position + Vector3(0, 12, 16)
	for i in 12:
		var spot := target.position + Vector3(0, 12, 16).rotated(Vector3.UP, TAU * i / 12.0)
		var query := PhysicsRayQueryParameters3D.create(spot, target.position + Vector3.UP)
		query.exclude = [heli.get_rid()]
		var hit := heli.get_world_3d().direct_space_state.intersect_ray(query)
		if hit and hit.collider == target:
			best = spot
			break
	return best


## Merkt eine Maus-Drehung von 0.6 vor und misst, wie weit er nach 0.3 s ist.
func _measure_turn(heli: Helicopter, sensitivity: float) -> float:
	Settings.heli_sensitivity = sensitivity
	heli._turn_left = 0.6
	var before := heli.rotation.y
	await wait(0.3)
	var turned := absf(angle_difference(before, heli.rotation.y))
	heli._turn_left = 0.0
	return turned


func _join() -> void:
	check("connected", await wait_for(func() -> bool:
		if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
			main._on_join("127.0.0.1")
		return me() != null and rules.stats.size() == 5, 20.0))
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _client_ground() -> void:
	await _join()
	var id := multiplayer.get_unique_id()
	me().teleport(Vector3(0, 0.2, 20))
	await wait(0.5)
	await photo("1_joined")
	check("got eliminated", await wait_for(func() -> bool: return rules.stats[id].hp <= 0, 15.0))
	await wait(0.3)
	check("hint says you are out", ui._hint.text.begins_with("You are out"))
	await photo("2_out")
	check("back in the game", await wait_for(func() -> bool: return rules.stats[id].hp > 0, 6.0))
	await wait(0.5)


## Hubschrauber mit echten Tasten fliegen.
func _client_heli() -> void:
	await _join()
	var id := multiplayer.get_unique_id()
	var heli: Helicopter = main.get_node("World/Heli2")
	me().teleport(heli.position + Vector3(3, 0.3, 0))
	await wait(0.5)
	me()._enter_or_exit()
	check("entered helicopter", await wait_for(func() -> bool: return heli.pilot == id, 3.0))
	Input.action_press("jump")
	await wait(1.8)
	Input.action_release("jump")
	check("helicopter climbs", heli.position.y > 8.0)
	var start := heli.position
	Input.action_press("forward")
	await wait(1.0)
	await photo("3_flying")
	Input.action_release("forward")
	check("helicopter flies forward", start.distance_to(heli.position) > 8.0)
	await wait(3.0)
	var hover := heli.position
	await wait(0.7)
	check("hovers when keys are released", hover.distance_to(heli.position) < 0.8)

	# Lenken: traege bei 1.0, direkter bei hoeherer Empfindlichkeit.
	var slow := await _measure_turn(heli, 1.0)
	var fast := await _measure_turn(heli, 2.5)
	print("[client] turn after 0.3 s: slow=%.2f fast=%.2f" % [slow, fast])
	check("steering lags behind the mouse", slow > 0.02 and slow < 0.45)
	check("higher sensitivity steers faster", fast > slow * 1.5)
	Settings.heli_sensitivity = 1.0

	# Mit der Bordwaffe einen Uebungsgegner eliminieren.
	var points: int = rules.stats[id].points
	var target := rules.get_player(-3)
	heli.position = _free_firing_spot(heli, target)
	heli.velocity = Vector3.ZERO
	Input.action_press("shoot")
	var photographed := false
	var end := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < end and rules.stats[id].points == points:
		var wanted := heli._camera.global_position.direction_to(target.global_position + Vector3.UP)
		heli.rotation.y = atan2(-wanted.x, -wanted.z)
		heli._pivot.rotation.x = asin(wanted.y)
		await get_tree().physics_frame
		if not photographed and rules.stats[-3].hp < Classes.LIST[Classes.GUNNER].hp:
			photographed = true
			await photo("4_heli_gun")
	Input.action_release("shoot")
	print("[heli client] dummy at %s hp %d, heli at %s" % [
		target.position, rules.stats[-3].hp, heli.position])
	await photo("4b_after_gun")
	check("dummy eliminated from the helicopter", rules.stats[id].points == points + 1)
	var height := heli.position.y
	Input.action_press("down")
	await wait(0.8)
	Input.action_release("down")
	check("shift makes it sink", heli.position.y < height - 1.0)
	var shift := InputMap.action_get_events("down")[0] as InputEventKey
	check("sink key is shift", shift.physical_keycode == KEY_SHIFT)
	ui._set_pause(true)
	await wait(0.1)
	await photo("5_pause")
	ui._set_pause(true)
	me()._enter_or_exit()
	check("left helicopter", await wait_for(func() -> bool: return heli.pilot == 0, 3.0))
	await wait(0.3)
	check("figure is back next to it", me().vehicle == null and me().model.visible)


## Dreht den Hubschrauber so, dass das Fadenkreuz auf dem Punkt liegt.
func aim_heli(heli: Helicopter, point: Vector3) -> void:
	for i in 3:
		var wanted := heli._camera.global_position.direction_to(point)
		heli.rotation.y = atan2(-wanted.x, -wanted.z)
		heli._pivot.rotation.x = asin(wanted.y)
		await get_tree().physics_frame


func _host_weapons() -> void:
	main._on_host()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	check("client joined", await wait_for(func() -> bool: return human_ids().size() == 2, 20.0))
	check("rocket is visible at host", await wait_for(func() -> bool: return rules._rockets.size() > 0, 15.0))
	check("client leaves cleanly", await wait_for(func() -> bool: return human_ids().size() == 1, 25.0))
	await wait(0.5)
	check("no rockets left behind", rules._rockets.is_empty())


## Cockpit, Zoom, Ueberhitzung und Raketen.
func _client_weapons() -> void:
	await _join()
	var id := multiplayer.get_unique_id()
	var heli: Helicopter = main.get_node("World/Heli2")
	var weapons := heli.weapons
	me().teleport(heli.position + Vector3(3, 0.3, 0))
	await wait(0.4)
	me()._enter_or_exit()
	check("entered helicopter", await wait_for(func() -> bool: return heli.pilot == id, 3.0))
	heli.position = Vector3(0, 14, 30)
	heli.velocity = Vector3.ZERO
	await aim_heli(heli, Vector3(0, 2, -20))

	# Cockpit
	heli._cockpit_view = true
	heli._apply_view()
	await aim_heli(heli, Vector3(0, 2, -20))
	await wait(0.3)
	check("cockpit visible, hull hidden", heli._cockpit.visible and not heli._body.visible)
	await photo("1_cockpit")
	Input.action_press("aim")
	await wait(0.6)
	check("zoom narrows the view", heli._camera.fov < 32.0)
	await photo("2_zoom")
	Input.action_release("aim")
	await wait(0.6)
	check("zoom goes back", heli._camera.fov > 70.0)

	# Ueberhitzung: Dauerfeuer in die Luft
	await aim_heli(heli, Vector3(0, 30, -60))
	Input.action_press("shoot")
	var began := Time.get_ticks_msec()
	check("gun overheats", await wait_for(func() -> bool: return weapons.overheated, 6.0))
	print("[weapons client] overheated after %.1f s" % ((Time.get_ticks_msec() - began) / 1000.0))
	var heat := weapons.heat
	await wait(0.4)
	check("no shooting while overheated", weapons.heat < heat)
	await photo("3_overheated")
	Input.action_release("shoot")
	check("gun cools down", await wait_for(func() -> bool: return not weapons.overheated, 5.0))

	# Raketen, von aussen gesehen
	heli._cockpit_view = false
	heli._apply_view()
	var target := rules.get_player(-3)
	heli.position = _free_firing_spot(heli, target)
	heli.velocity = Vector3.ZERO
	var points: int = rules.stats[id].points
	var before := weapons.rockets
	var photographed := false
	Input.action_press("rocket")
	var end := Time.get_ticks_msec() + 9000
	while Time.get_ticks_msec() < end and rules.stats[id].points == points:
		await aim_heli(heli, target.global_position + Vector3.UP * 0.6)
		if not photographed and rules._rockets.size() > 0:
			photographed = true
			await photo("4_rocket")
	print("[weapons client] dummy at %s hp %d, heli at %s" % [
		target.position, rules.stats[-3].hp, heli.position])
	await photo("5_explosion")
	Input.action_release("rocket")
	check("rockets are used up", weapons.rockets < before)
	check("dummy eliminated by rocket", rules.stats[id].points > points)
	await wait(0.5)   # Die letzte Rakete ist vielleicht noch unterwegs zum Server.
	var count := weapons.rockets
	check("rockets reload", await wait_for(func() -> bool: return weapons.rockets > count, 6.0))
	me()._enter_or_exit()
	check("left helicopter", await wait_for(func() -> bool: return heli.pilot == 0, 3.0))
	await wait(0.3)
	check("hull visible and panel gone", heli._body.visible and not ui._heli_panel.visible)