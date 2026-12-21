extends Node
## Automatischer Test: Zwei Fenster (Host und Client) spielen kurz gegeneinander.
## Start: tests/run_test.ps1 (startet alle vier Fenster)

var role := "host"
var part := "ground"   # "ground", "heli", "weapons" oder "human". Alle Teile laufen gleichzeitig.
var shots := ""
var failed := 0
var main: Node3D
var rules: Rules
var ui: GameUI
var _held := {}
var _down_key: InputEventKey


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			role = arg.trim_prefix("--role=")
		elif arg.begins_with("--part="):
			part = arg.trim_prefix("--part=")
		elif arg.begins_with("--shots="):
			shots = arg.trim_prefix("--shots=")
	Net.test_mode = true
	AudioServer.set_bus_mute(0, true)   # Leise testen
	Net.port = { "ground": 7801, "heli": 7802, "weapons": 7803, "human": 7804, "sniper": 7805, "flight": 7806, "grenades": 7807, "bots": 7808, "village": 7809, "exe": 7810 }[part]   # Eigene Ports, stoert kein echtes Spiel.
	Settings.mouse_sensitivity = 1.0
	Settings.heli_sensitivity = 1.0
	Net.player_name = role
	Net.class_id = Classes.SOLDIER if role == "host" else Classes.GUNNER
	# Der Dorf-Client startet absichtlich mit der falschen Karte: Der Host muss sie ihm schicken.
	Net.map_id = World.VILLAGE if part in ["village", "exe"] and role == "host" else World.TRAINING
	BotBrain.attack = part == "bots"   # Sonst wuerden die Bots jeden anderen Test stoeren.
	if part == "sniper":
		Net.class_id = Classes.SNIPER
	main = load("res://scenes/main.tscn").instantiate()
	if part == "exe":   # Gleicher Platz im Baum wie in der .exe, sonst finden sich beide nicht.
		get_tree().root.add_child.call_deferred(main)
		await main.ready
	else:
		add_child(main)
	_ignore_real_input()
	rules = main.get_node("Rules")
	ui = main.get_node("UI")
	# Sicherheitsnetz: niemals ewig laufen.
	get_tree().create_timer(50.0).timeout.connect(func() -> void:
		print("[%s] FAIL timeout" % role)
		get_tree().quit(2))
	await call("_%s_%s" % [role, part])
	print("[%s %s] FINISHED failed=%d" % [part, role, failed])
	get_tree().quit(1 if failed else 0)


## Wer nebenbei am PC arbeitet, soll den Test nicht stoeren, und der Test ihn nicht:
## Die Fenster nehmen weder Fokus noch echte Klicks und Tasten an.
func _ignore_real_input() -> void:
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_MOUSE_PASSTHROUGH, true)
	_down_key = InputMap.action_get_events("down")[0]
	for action in InputMap.get_actions():
		if not action.begins_with("ui_"):
			InputMap.action_erase_events(action)


## Taste gedrueckt halten. Godot laesst Tasten los, wenn das Fenster den Fokus verliert.
## Bei vielen Testfenstern passiert das staendig, darum druecken wir sie dann neu.
func hold(action: String) -> void:
	_held[action] = true
	Input.action_press(action)


func let_go(action: String) -> void:
	_held.erase(action)
	Input.action_release(action)


func _physics_process(_delta: float) -> void:
	for action: String in _held:
		if not Input.is_action_pressed(action):
			print("[%s %s] window lost focus, pressing %s again" % [part, role, action])
			Input.action_press(action)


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
	hold("shoot")
	var end := Time.get_ticks_msec() + seconds * 1000.0
	while Time.get_ticks_msec() < end and rules.stats[target_id].hp > 0:
		await aim_at(rules.get_player(target_id).global_position + Vector3.UP * 1.0)
	let_go("shoot")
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
	check("legs found", me().figure._legs.size() == 2)

	# Laufen mit echter Taste.
	var start := me().position
	hold("forward")
	await wait(0.6)
	let_go("forward")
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
	check("own figure hidden in first person", not me().model.visible and me().arms.visible)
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
	heli.rig.yaw = heli.rotation.y + 0.6
	var before := heli.rotation.y
	await wait(0.3)
	var turned := absf(angle_difference(before, heli.rotation.y))
	heli.rig.yaw = heli.rotation.y
	await wait(0.6)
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
	hold("jump")
	await wait(2.6)
	let_go("jump")
	check("helicopter climbs", heli.position.y > 8.0)
	var start := heli.position
	hold("forward")
	await wait(1.6)
	await photo("3_flying")
	let_go("forward")
	check("helicopter flies forward", start.distance_to(heli.position) > 8.0)
	await wait(5.0)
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
	hold("shoot")
	var photographed := false
	var end := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < end and rules.stats[id].points == points:
		await aim_heli(heli, target.global_position + Vector3.UP)
		if not photographed and rules.stats[-3].hp < Classes.LIST[Classes.GUNNER].hp:
			photographed = true
			await photo("4_heli_gun")
	let_go("shoot")
	print("[heli client] dummy at %s hp %d, heli at %s" % [
		target.position, rules.stats[-3].hp, heli.position])
	await photo("4b_after_gun")
	check("dummy eliminated from the helicopter", rules.stats[id].points == points + 1)
	var height := heli.position.y
	hold("down")
	await wait(0.8)
	let_go("down")
	check("shift makes it sink", heli.position.y < height - 1.0)
	var shift := _down_key
	check("sink key is shift", shift.physical_keycode == KEY_SHIFT)
	ui._set_pause(true)
	await wait(0.1)
	await photo("5_pause")
	ui._open_settings()
	await wait(0.1)
	await photo("6_settings")
	ui._close_settings()
	check("settings go back to the pause menu", ui._pause.visible and not ui._settings.visible)
	ui._set_pause(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	me()._enter_or_exit()
	check("left helicopter", await wait_for(func() -> bool: return heli.pilot == 0, 3.0))
	await wait(0.3)
	check("figure is back next to it", me().vehicle == null and me().model.visible)


## Dreht den Hubschrauber so, dass das Fadenkreuz auf dem Punkt liegt.
func aim_heli(heli: Helicopter, point: Vector3) -> void:
	for i in 3:
		var wanted := heli.rig.camera.global_position.direction_to(point)
		heli.rotation.y = atan2(-wanted.x, -wanted.z)
		heli.flight.settle(heli.rotation.y, asin(wanted.y))
		heli.rig.yaw = heli.rotation.y
		heli.rig.pitch = heli.flight.gun_pitch
		await get_tree().physics_frame


func _host_weapons() -> void:
	main._on_host()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	check("client joined", await wait_for(func() -> bool: return human_ids().size() == 2, 20.0))
	check("rocket is visible at host", await wait_for(func() -> bool: return rules._rockets.size() > 0, 25.0))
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
	heli.rig.set_inside(true)
	heli.apply_view()
	await wait(0.7)
	await aim_heli(heli, Vector3(0, 2, -20))
	await wait(0.2)
	check("cockpit visible, hull hidden", heli.cockpit.visible and not heli.visual.body.visible)
	await photo("1_cockpit")
	hold("aim")
	await wait(0.6)
	check("zoom narrows the view", heli.rig.camera.fov < 32.0)
	await photo("2_zoom")
	let_go("aim")
	await wait(0.6)
	check("zoom goes back", heli.rig.camera.fov > 70.0)

	# Ueberhitzung: Dauerfeuer in die Luft
	await aim_heli(heli, Vector3(0, 30, -60))
	hold("shoot")
	var began := Time.get_ticks_msec()
	check("gun overheats", await wait_for(func() -> bool: return weapons.overheated, 6.0))
	print("[weapons client] overheated after %.1f s" % ((Time.get_ticks_msec() - began) / 1000.0))
	var heat := weapons.heat
	await wait(0.4)
	check("no shooting while overheated", weapons.heat < heat)
	await photo("3_overheated")
	let_go("shoot")
	check("gun cools down", await wait_for(func() -> bool: return not weapons.overheated, 5.0))

	# Raketen, von aussen gesehen
	heli.rig.set_inside(false)
	heli.apply_view()
	var target := rules.get_player(-3)
	heli.position = _free_firing_spot(heli, target)
	heli.velocity = Vector3.ZERO
	var points: int = rules.stats[id].points
	var before := weapons.rockets
	var photographed := false
	weapons.select_rockets(true)
	check("switching takes a moment", weapons._cooldown > 0.3)
	var heat_before := weapons.heat
	hold("shoot")
	var end := Time.get_ticks_msec() + 9000
	while Time.get_ticks_msec() < end and rules.stats[id].points == points:
		await aim_heli(heli, target.global_position + Vector3.UP * 0.6)
		if not photographed and rules._rockets.size() > 0:
			photographed = true
			await photo("4_rocket")
	print("[weapons client] dummy at %s hp %d, heli at %s" % [
		target.position, rules.stats[-3].hp, heli.position])
	await photo("5_explosion")
	let_go("shoot")
	check("minigun stays silent with rockets selected", weapons.heat <= heat_before)
	check("rockets are used up", weapons.rockets < before)
	check("dummy eliminated by rocket", rules.stats[id].points > points)
	await wait(0.5)   # Die letzte Rakete ist vielleicht noch unterwegs zum Server.
	var count := weapons.rockets
	check("rockets reload", await wait_for(func() -> bool: return weapons.rockets > count, 6.0))
	me()._enter_or_exit()
	check("left helicopter", await wait_for(func() -> bool: return heli.pilot == 0, 3.0))
	await wait(0.3)
	check("hull visible and panel gone", heli.visual.body.visible and not ui._heli_panel.visible)
	# Granaten als Mitspieler
	me().teleport(Vector3(0, 0.1, 60))
	me().head.rotation.x = 0.0
	await wait(0.3)
	press_grenade()
	check("client throws three grenades", await wait_for(func() -> bool: return rules._rockets.size() == 3, 3.0))
	await wait(3.0)
	check("client grenades are gone after exploding", rules._rockets.is_empty())
	check("server counts the throw", me().weapons.grenades == 1)


## Alles rund um die Figur, ohne Client: Ausdauer, Nachladen, Messer, Flugkurve, Bilder.
func _host_human() -> void:
	main._on_host()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await wait(0.4)
	await _photo_poses()
	var player := me()
	var weapons := player.weapons
	player.teleport(Vector3(0, 0.1, 40))
	player.rotation.y = 0.0

	# Sprinten und springen kosten Ausdauer.
	hold("forward")
	hold("sprint")
	await wait(0.8)
	check("sprinting costs stamina", player.stamina < 90.0 and player.sprinting)
	check("gun is held up while sprinting", player.figure._sprint > 0.9
			and player.figure.muzzle_position().y > player.position.y + 1.9)
	await photo("2_sprint")
	player._first_person = true
	player._apply_camera_mode()
	await wait(0.1)
	await photo("2b_sprint_first_person")
	player._first_person = false
	player._apply_camera_mode()
	hold("shoot")
	await wait(0.1)
	check("no shot while the gun comes down", weapons.ammo == 18 and not player.sprinting)
	await wait(0.3)
	check("shot after the sprint", weapons.ammo < 18)
	let_go("shoot")
	await wait(0.2)
	var before := player.stamina
	hold("jump")
	await wait(0.25)
	let_go("jump")
	check("jumping costs stamina", player.stamina < before - 15.0 and player.position.y > 0.5)
	await photo("3_jump")
	check("out of breath after a long sprint", await wait_for(func() -> bool: return player._exhausted, 6.0))
	await wait(0.1)
	check("no sprint without stamina", not player.sprinting)
	let_go("sprint")
	let_go("forward")
	check("stamina comes back", await wait_for(func() -> bool: return player.stamina > 60.0, 5.0))

	# Maus hoch/runter umgekehrt
	player.head.rotation.x = 0.0
	Settings.invert_foot = true
	player.look(Vector2(0, 50))
	var inverted := player.head.rotation.x
	player.head.rotation.x = 0.0
	Settings.invert_foot = false
	player.look(Vector2(0, 50))
	check("mouse up/down can be inverted", inverted > 0.05 and player.head.rotation.x < -0.05)
	player.head.rotation.x = 0.0

	# Magazin leer schiessen, dann laedt er von selbst nach.
	player.teleport(Vector3(0, 0.1, 40))
	hold("shoot")
	await wait(0.6)
	check("crosshair ring pulses with shots", ui._crosshair._pulses.size() > 0)
	check("figure raises the gun while shooting", player.figure._aim > 0.9)
	await photo("4_shooting")
	player._first_person = true
	player._apply_camera_mode()
	await wait(0.4)
	check("first person shoots from the hip", player._aim_blend == 0.0 and weapons.raised > 0.0)
	await photo("5_first_person_hip")
	hold("aim")
	await wait(0.35)
	check("aiming looks through the sight", player.arms.visible and player._aim_blend > 0.9
			and not player.model.visible)
	await photo("5b_first_person_sight")
	player._first_person = false
	player._apply_camera_mode()
	await wait(0.3)
	check("third person only zooms", player.model.visible and not player.arms.visible
			and player.camera.fov < 52.0 and player.arm.spring_length > 3.0 and ui._crosshair.show_dot)
	await photo("5c_third_person_zoom")
	let_go("aim")
	await wait(0.4)
	check("zoom goes back", player.camera.fov > 73.0)
	player._first_person = true
	player._apply_camera_mode()
	check("magazine runs empty", await wait_for(func() -> bool: return weapons.ammo == 0, 5.0))
	let_go("shoot")
	await wait(0.6)
	check("reloading starts by itself", weapons.reload_progress() > 0.0)
	await photo("6_reload")
	check("18 shots again", await wait_for(func() -> bool: return weapons.ammo == 18, 3.0))
	check("server counts 18 too", weapons._server_ammo == 18)

	# Lautstaerke
	var old_volume := Settings.volume_weapons
	Settings.volume_weapons = 0.5
	Sfx.apply_volumes()
	var bus := AudioServer.get_bus_index("Weapons")
	check("weapon volume changes", absf(AudioServer.get_bus_volume_db(bus) - linear_to_db(0.5)) < 0.1)
	Settings.volume_weapons = old_volume
	Sfx.apply_volumes()

	# Wurfmesser
	weapons.select_knife(true)
	await wait(0.5)
	await photo("7_knife_first_person")
	player._first_person = false
	player._apply_camera_mode()
	player.head.rotation.x = 0.2
	hold("shoot")
	var knife: Projectile = null
	var end := Time.get_ticks_msec() + 2000
	while knife == null and Time.get_ticks_msec() < end:
		await get_tree().physics_frame
		for node in main.get_node("World").get_children():
			if node is Projectile:
				knife = node
	let_go("shoot")
	check("knife flies", knife != null)
	var rising := knife.velocity.y
	await wait(0.4)
	await photo("8_knife_flight")
	check("knife flies in a curve", is_instance_valid(knife) and knife.velocity.y < rising - 4.0)
	player.head.rotation.x = 0.0

	var dummy := rules.get_player(-1)
	var points: int = rules.stats[1].points
	player.teleport(dummy.position + Vector3(0, 0.1, 4))
	await wait(0.2)
	check("dummy eliminated with knives", await shoot_until_out(-1, 8.0))
	print("[human] points before %d, now %d" % [points, rules.stats[1].points])
	check("point for the knife", rules.stats[1].points > points)

	# Bullet Drop: dieselbe Rechnung wie im Spiel, nur in freier Luft.
	rules.launch("rifle", 1, Vector3(0, 40, 70), Vector3.FORWARD)
	var bullet: Projectile = main.get_node("World").get_child(-1)
	await wait(0.5)
	check("bullets drop", is_instance_valid(bullet) and bullet.position.y < 39.5)
	if is_instance_valid(bullet):
		print("[human] bullet dropped %.2f m after %.0f m" % [40.0 - bullet.position.y, 70.0 - bullet.position.z])


## Zielfernrohr, dazu das Maschinengewehr aus der Ich-Perspektive.
func _host_sniper() -> void:
	main._on_host()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await wait(0.4)
	var player := me()
	player.teleport(Vector3(0, 0.1, 40))
	player.rotation.y = 0.0
	hold("aim")
	await wait(0.6)
	check("sniper only zooms in third person", player.model.visible and not ui._scope.visible
			and ui._crosshair.show_dot and player.camera.fov < 22.0)
	await photo("0_third_person_zoom")
	player._first_person = true
	player._apply_camera_mode()
	await wait(0.2)
	check("scope is visible while aiming", ui._scope.visible and not ui._crosshair.show_dot)
	check("scope zooms in", player.camera.fov < 22.0)
	await photo("1_scope")
	hold("shoot")
	await wait(0.1)
	let_go("shoot")
	check("sniper shot used one round", player.weapons.ammo == 17)
	let_go("aim")
	await wait(0.5)
	check("scope is gone after aiming", not ui._scope.visible and player.arms.visible)
	await wait(1.0)
	await photo("2_first_person")
	player.arms.hide()
	var arms := FirstPerson.new()
	player.camera.add_child(arms)
	arms.setup("mg", player.figure.sleeve_material, player.figure.glove_material)
	arms.animate(0.0, 0.0, 0.0, 0.0, false, -1.0, -1.0)
	await photo("3_mg_hip")
	arms.animate(0.0, 0.0, 1.0, 0.0, false, -1.0, -1.0)
	await photo("4_mg_sight")


## Stellt alle drei Klassen in allen Posen nebeneinander auf und fotografiert sie.
func _photo_poses() -> void:
	var stage := Node3D.new()
	stage.position = Vector3(0, 60, 0)
	main.add_child(stage)
	var camera := Camera3D.new()
	stage.add_child(camera)
	camera.fov = 35.0
	var old := me().camera
	for class_id in 3:
		var figures: Array[Figure] = []
		for i in 7:
			var figure := Figure.new()
			stage.add_child(figure)
			figure.setup(class_id, i % 2)
			figure.position.x = (i - 3) * 1.75
			figure.rotation.y = -PI * 0.7   # Schraeg zur Kamera gedreht.
			figures.append(figure)
		figures[1].local_velocity = Vector3(0, 0, -5.5)
		figures[2].local_velocity = Vector3(0, 0, -8.5)
		figures[2].sprinting = true
		figures[3].grounded = false
		figures[4].aiming = true
		figures[5].reload = 0.42
		figures[6].knife_out = true
		figures[6].throwing = 0.3
		for i in 40:
			for figure in figures:
				figure.animate(1.0 / 60.0)
		camera.position = Vector3(0, 1.4, 12.5)
		camera.rotation = Vector3(-0.03, 0, 0)
		camera.make_current()
		ui.hide()
		await wait(0.1)
		await photo("1_poses_%d" % class_id)
		for figure in figures:
			figure.queue_free()
	ui.show()
	old.make_current()
	stage.queue_free()


## Rechnet nur die Flugphysik, ohne Spielwelt. Damit laesst sie sich exakt vergleichen.
func _simulate(steps_per_second: int, seconds: float, input: Callable) -> Dictionary:
	var flight := HeliFlight.new()
	flight.engine_on = true
	flight.rotor_power = 1.0
	var delta := 1.0 / steps_per_second
	var velocity := Vector3.ZERO
	var pos := Vector3.ZERO
	var yaw := 0.0
	var top_yaw := 0.0
	for i in int(seconds * steps_per_second):
		input.call(flight, i * delta)
		yaw = flight.next_yaw(delta, yaw)
		top_yaw = maxf(top_yaw, yaw)
		velocity = flight.next_velocity(delta, velocity, yaw, false)
		pos += velocity * delta
	var result := { "velocity": velocity, "position": pos, "yaw": yaw, "top_yaw": top_yaw, "tilt": flight.tilt }
	flight.free()
	return result


## Flugphysik, Fadenkreuz und Hitmarker, ohne Client.
func _host_flight() -> void:
	# 1. Reine Rechnung
	var ahead := func(flight: HeliFlight, _t: float) -> void: flight.stick = Vector2(0, -1)
	var full := _simulate(60, 8.0, ahead)
	print("[flight] top speed %.1f m/s, height change %.2f m" % [-full.velocity.z, full.position.y])
	check("reaches top forward speed", absf(-full.velocity.z - 24.0) < 1.0)
	check("keeps its height in fast flight", absf(full.position.y) < 0.3)
	var backward := _simulate(60, 8.0, func(flight: HeliFlight, _t: float) -> void: flight.stick = Vector2(0, 1))
	var sideways := _simulate(60, 8.0, func(flight: HeliFlight, _t: float) -> void: flight.stick = Vector2(1, 0))
	print("[flight] backward %.1f m/s, sideways %.1f m/s" % [backward.velocity.z, sideways.velocity.x])
	check("backward has its own top speed", absf(backward.velocity.z - 14.0) < 1.0 and backward.tilt.y > 0.25)
	check("sideways has its own top speed", absf(sideways.velocity.x - 17.0) < 1.0 and sideways.tilt.x > 0.3)
	var climb := _simulate(60, 4.0, func(flight: HeliFlight, _t: float) -> void: flight.lift_input = 1.0)
	var sink := _simulate(60, 4.0, func(flight: HeliFlight, _t: float) -> void: flight.lift_input = -1.0)
	print("[flight] climb %.1f m/s, sink %.1f m/s" % [climb.velocity.y, sink.velocity.y])
	check("climbs and sinks near its limits", absf(climb.velocity.y - 10.0) < 1.0 and absf(sink.velocity.y + 9.0) < 1.0)
	var mixed := func(flight: HeliFlight, t: float) -> void:
		flight.stick = Vector2(1, -1).limit_length() if t < 1.5 else Vector2(-1, 0)
		flight.lift_input = 1.0 if t < 1.0 else 0.0
		flight.aim_yaw = 0.7 if t < 1.2 else -0.4
	var at_30: Vector3 = _simulate(30, 3.0, mixed).position
	var at_60: Vector3 = _simulate(60, 3.0, mixed).position
	var at_144: Vector3 = _simulate(144, 3.0, mixed).position
	print("[flight] same flight at 30/60/144 steps: ", at_30, at_60, at_144)
	check("same flight at different frame rates", at_30.distance_to(at_144) < 1.5 and at_60.distance_to(at_144) < 0.7)
	var turn := _simulate(60, 3.0, func(flight: HeliFlight, _t: float) -> void: flight.aim_yaw = 0.6)
	print("[flight] turn to 0.6: ends at %.3f, highest %.3f" % [turn.yaw, turn.top_yaw])
	check("turn settles with little overshoot", absf(turn.yaw - 0.6) < 0.01 and turn.top_yaw < 0.68)
	var coast := func(flight: HeliFlight, t: float) -> void:
		flight.stick = Vector2(0, -1) if t < 4.0 else Vector2.ZERO
	var gliding: float = -_simulate(60, 5.0, coast).velocity.z
	var stopped: float = -_simulate(60, 11.0, coast).velocity.z
	var braking := func(flight: HeliFlight, t: float) -> void:
		coast.call(flight, t)
		flight.brake = t >= 4.0
	var braked: float = -_simulate(60, 5.0, braking).velocity.z
	print("[flight] 1 s after letting go %.1f m/s, with brake %.1f, after 7 s %.2f" % [gliding, braked, stopped])
	check("keeps momentum, then slows down", gliding > 6.0 and absf(stopped) < 0.5)
	check("brake is much stronger", braked < gliding * 0.5)

	# 2. Im Spiel mit echten Tasten
	main._on_host()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await wait(0.3)
	var heli: Helicopter = main.get_node("World/Heli2")
	me().teleport(heli.position + Vector3(3, 0.3, 0))
	await wait(0.3)
	me()._enter_or_exit()
	await wait_for(func() -> bool: return heli.pilot == 1, 2.0)
	# Mit gemerkter Cockpit-Ansicht einsteigen: erst ankommen, dann Cockpit zeigen.
	heli.rig.inside = true
	await wait_for(func() -> bool: return heli.rig.camera.current, 0.3)
	check("hull stays until the camera arrives", heli.visual.body.visible and not heli.cockpit.visible)
	heli.rig.inside = false
	check("camera glides in when entering",
			await wait_for(func() -> bool: return heli.rig._entering > 0.0 and heli.rig.camera.current, 0.3))
	hold("jump")
	await wait(0.7)
	check("camera has arrived", heli.rig._entering == 0.0 and heli.rig.arm.spring_length > 11.0)
	check("rotor blows dust near the ground", heli.visual._dust.emitting)
	await photo("0_takeoff_dust")
	check("takes off", await wait_for(func() -> bool: return heli.position.y > 12.0, 5.0))
	let_go("jump")
	await wait(2.5)   # Nach dem Steigen kurz auslaufen lassen.
	var low := INF
	var high := -INF
	for i in 60:
		await get_tree().physics_frame
		low = minf(low, heli.position.y)
		high = maxf(high, heli.position.y)
	print("[flight] hover moves %.3f m" % (high - low))
	check("hovers calmly", high - low < 0.05)
	check("no dust high up", not heli.visual._dust.emitting)

	# Kamerafahrt ins Cockpit: kein Sprung zwischen zwei Bildern
	var farthest := 0.0
	var camera_at := heli.rig.camera.global_position
	heli.rig.set_inside(true)
	var frames := 0
	while not heli.rig.in_cockpit() and frames < 300:
		await get_tree().process_frame
		farthest = maxf(farthest, camera_at.distance_to(heli.rig.camera.global_position))
		camera_at = heli.rig.camera.global_position
		frames += 1
	print("[flight] camera needs %d frames into the cockpit, biggest step %.1f m" % [frames, farthest])
	check("camera glides into the cockpit", frames > 3 and farthest < 8.0 and heli.cockpit.visible)
	heli.rig.set_inside(false)
	await wait(0.5)
	check("hull is back outside", heli.visual.body.visible and not heli.cockpit.visible)

	# Fadenkreuz: Maus reisst zur Seite, der Ring kommt nach.
	Settings.heli_sensitivity = 1.0
	heli.rig.turn(0.5)
	heli.rig.pitch = -0.35
	await wait(0.12)
	check("ring lags behind the dot", ui._crosshair.ring_offset.length() > 60.0 and not ui._crosshair.locked)
	await photo("1_ring_lags")
	check("ring reaches the dot", await wait_for(func() -> bool: return ui._crosshair.locked, 3.0))
	await wait(0.8)
	check("ring stays on the dot", ui._crosshair.locked)
	await photo("2_ring_locked")
	# Kommt die Kugel wirklich dort an, wo der Ring liegt?
	var wanted := heli.gun_target()
	var landed := [Vector3.INF]
	rules.launch("minigun", 1, heli.muzzle_position(), Vector3.UP)   # Waermt nur das Nachladen der Klassen vor.
	hold("shoot")
	await wait(0.05)
	let_go("shoot")
	for node in main.get_node("World").get_children():
		if node is Projectile and node.velocity.normalized().y < 0.5:
			var real: Callable = node.on_hit
			node.on_hit = func(projectile: Projectile, hit: Dictionary) -> void:
				landed[0] = hit.position
				real.call(projectile, hit)
	await wait(1.0)
	print("[flight] shot lands %.2f m from the ring" % wanted.distance_to(landed[0]))
	var gun := heli.muzzle_position()
	var off := rad_to_deg((wanted - gun).angle_to(landed[0] - gun))
	check("shot lands inside the ring", off < Weapons.DATA["minigun"].spread + 0.4)

	# Vorwaerts, Richtungswechsel, Bremsen
	heli.position = Vector3(0, 14, 60)
	heli.velocity = Vector3.ZERO
	await aim_heli(heli, Vector3(0, 6, -60))
	ui._debug_on = true
	var jump := 0.0
	var last := heli.velocity
	hold("forward")
	for i in 90:
		await get_tree().physics_frame
		jump = maxf(jump, last.distance_to(heli.velocity))
		last = heli.velocity
	await photo("3_forward")
	check("nose goes down when flying forward", heli.visual.rotation.x < -0.3)
	let_go("forward")
	hold("left")
	for i in 50:
		await get_tree().physics_frame
		jump = maxf(jump, last.distance_to(heli.velocity))
		last = heli.velocity
	await photo("4_bank_left")
	check("banks to the left", heli.visual.rotation.z > 0.3)
	let_go("left")
	hold("right")
	for i in 40:
		await get_tree().physics_frame
		jump = maxf(jump, last.distance_to(heli.velocity))
		last = heli.velocity
	let_go("right")
	print("[flight] biggest change in one step %.2f m/s" % jump)
	check("no sudden jumps in speed", jump < 0.8)
	hold("back")
	await wait(1.4)
	check("flies backward with the nose up", heli.flight.tilt.y > 0.2 and heli.visual.rotation.x > 0.2
			and heli.velocity.rotated(Vector3.UP, -heli.rotation.y).z > 3.0)
	await photo("4b_backward")
	let_go("back")
	hold("brake")
	await wait(1.6)
	let_go("brake")
	print("[flight] speed after braking %.2f" % heli.velocity.length())
	check("brake stops it", heli.velocity.length() < 1.0)

	# Landen
	heli.position = Vector3(0, 7, 40)
	heli.velocity = Vector3.ZERO
	hold("down")
	check("lands", await wait_for(func() -> bool: return heli.is_on_floor(), 4.0))
	check("small bounce", heli.velocity.y > 0.5 and heli.velocity.y < 3.5)
	await wait(0.1)
	await photo("5_landing")
	await wait(1.2)
	check("rests on the ground and is intact", heli.position.y < 0.3 and heli.intact)
	let_go("down")

	# Aufprall mit vollem Tempo gegen einen Turm
	heli.position = Vector3(40, 8, -25)
	heli.velocity = Vector3(0, 0, -22)
	hold("forward")
	check("hard collision destroys it", await wait_for(func() -> bool: return not heli.intact, 3.0))
	let_go("forward")
	ui._debug_on = false
	await wait_for(func() -> bool: return me().alive, 5.0)

	# Hitmarker
	ui._show_hit(false)
	await wait(0.05)
	await photo("6_hitmarker")
	await wait(0.4)
	me().ui.pulse_crosshair()
	ui._show_hit(true)
	await wait(0.08)
	await photo("7_hitmarker_out")
	check("back on foot with the dot", not ui._crosshair.heli_mode and ui._crosshair.show_dot)


## Drueckt einmal die echte Taste G.
func press_grenade() -> void:
	var event := InputEventAction.new()
	event.action = "grenade"
	event.pressed = true
	Input.parse_input_event(event)


## Wartet, bis die naechste Salve eingeschlagen ist, und gibt die drei Punkte zurueck.
func _throw_grenades(photo_title: String) -> Array[Vector3]:
	var points: Array[Vector3] = []
	press_grenade()
	await wait(0.15)
	await photo(photo_title + "_hand")
	await wait_for(func() -> bool: return rules._rockets.size() == 3, 3.0)
	check("three grenades at once", rules._rockets.size() == 3)
	for grenade: Projectile in rules._rockets.values():
		var real := grenade.on_hit
		grenade.on_hit = func(projectile: Projectile, hit: Dictionary) -> void:
			points.append(hit.position)
			real.call(projectile, hit)
	await wait(0.35)
	await photo(photo_title)
	await wait_for(func() -> bool: return points.size() == 3, 6.0)
	return points


func _widest(points: Array[Vector3]) -> float:
	var widest := 0.0
	for a in points:
		for b in points:
			widest = maxf(widest, a.distance_to(b))
	return widest


## Streuung der Minigun, Dreifach-Granaten und ihr Schaden, ohne Client.
func _host_grenades() -> void:
	# Streuung rechnen
	var worst := 0.0
	var sum := 0.0
	for i in 2000:
		var angle := rad_to_deg(Vector3.FORWARD.angle_to(Weapons.scatter(Vector3.FORWARD, 2.4)))
		worst = maxf(worst, angle)
		sum += angle
	check("minigun spread stays in its limit", worst < 2.45 and sum / 2000.0 > 1.0)

	main._on_host()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await wait(0.3)
	for i in 3:
		rules.get_player(-1 - i).set_physics_process(false)   # Uebungsgegner stehen still.

	# Schaden: eine Granate = 2/6, drei Granaten = raus. Fuer jede Klasse gleich.
	for i in 3:
		var id := -1 - i
		var dummy := rules.get_player(id)
		dummy.teleport(Vector3(-20.0 + 20.0 * i, 0.1, 66))
	await wait(0.2)
	for throw_number in 3:
		for i in 3:
			rules.launch("grenade", 1, rules.get_player(-1 - i).position + Vector3(0, 9, 0.2), Vector3.DOWN)
		await wait(0.7)
		var left: Array = [-1, -2, -3].map(func(id: int) -> int: return rules.stats[id].hp)
		print("[grenades] hp left after %d: %s" % [throw_number + 1, left])
		if throw_number == 0:
			check("one grenade takes 2/6", left == [66, 53, 100])
		elif throw_number == 2:
			check("three grenades eliminate every class", left == [0, 0, 0])

	# Aus dem Hubschrauber
	var heli: Helicopter = main.get_node("World/Heli2")
	me().teleport(heli.position + Vector3(3, 0.3, 0))
	await wait(0.3)
	me()._enter_or_exit()
	await wait_for(func() -> bool: return heli.pilot == 1, 2.0)
	heli.position = Vector3(0, 14, 60)
	heli.velocity = Vector3.ZERO
	await aim_heli(heli, Vector3(0, 0, -20))
	hold("shoot")
	await wait(1.0)
	await photo("1_minigun_spray")
	let_go("shoot")
	hold("aim")
	await wait(0.6)
	await photo("2_zoom_ring")
	let_go("aim")
	await wait(0.6)

	# Zu Fuss: nah und weit werfen
	me()._enter_or_exit()
	await wait_for(func() -> bool: return heli.pilot == 0, 2.0)
	await wait(0.2)
	var player := me()
	player.teleport(Vector3(0, 0.1, 50))
	await wait(0.3)
	check("two throws ready", player.weapons.grenades == 2)
	await aim_at(Vector3(0, 0, 41))
	var near_target := Rules.aim_point(player.camera, player.arm, player)
	var near := await _throw_grenades("3_near")
	await photo("4_near_explosion")
	check("gun is back after the throw", await wait_for(func() -> bool: return player.figure.gun.visible, 1.0))
	player._first_person = true
	player._apply_camera_mode()
	await wait(0.4)
	await aim_at(Vector3(0, 0, 16))
	var far_target := Rules.aim_point(player.camera, player.arm, player)
	var far := await _throw_grenades("5_far")
	await photo("6_far_explosion")
	var middle := (far[0] + far[1] + far[2]) / 3.0
	print("[grenades] near %.0f m: %.1f m wide, far %.0f m: %.1f m wide, middle %.1f m off" % [
		player.position.distance_to(near_target), _widest(near),
		player.position.distance_to(far_target), _widest(far), middle.distance_to(far_target)])
	check("farther throws spread wider", _widest(far) > _widest(near) * 1.8)
	check("grenades land around the dot", middle.distance_to(far_target) < 2.0)
	check("no throws left", player.weapons.grenades == 0)
	press_grenade()
	await wait(0.6)
	check("empty means no throw", rules._rockets.is_empty())
	check("grenades come back", await wait_for(func() -> bool: return player.weapons.grenades > 0, 9.0))
	# In den Himmel gezielt: fliegt weit, aber nicht unendlich.
	player.head.rotation.x = 0.8
	var sky := await _throw_grenades("7_sky")
	print("[grenades] sky throw lands %.0f m away" % player.position.distance_to(sky[0]))
	check("longest throw is limited", player.position.distance_to(sky[0]) < 45.0)
	await wait(0.3)
	check("no grenades left behind", rules._rockets.is_empty())


## Wie viele von 1000 Schuessen treffen mich, wenn ich still stehe?
func _hit_share(bot: Player, accuracy: float) -> float:
	var hits := 0
	var from := bot.eye_position()
	var space := bot.get_world_3d().direct_space_state
	for i in 1000:
		var direction := BotBrain.shaky(from.direction_to(me().global_position + Vector3.UP), BotBrain.aim_error(accuracy))
		var query := PhysicsRayQueryParameters3D.create(from, from + direction * 60.0)
		query.exclude = [bot.get_rid()]
		var hit := space.intersect_ray(query)
		if hit and hit.collider == me():
			hits += 1
	return hits / 1000.0


## Bots: sehen, zielen wie ein Mensch, schiessen, um Haeuser laufen.
func _host_bots() -> void:
	main._on_host()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await wait(0.2)
	var bot := rules.get_player(-1)
	for id in [-1, -2, -3]:
		rules.get_player(id).set_physics_process(false)
	rules.get_player(-2).teleport(Vector3(60, 0.1, -70))
	rules.get_player(-3).teleport(Vector3(-60, 0.1, -70))

	# Genauigkeit auf 20 Meter
	me().teleport(Vector3(0, 0.05, 62))
	bot.teleport(Vector3(0, 0.05, 42))
	bot.rotation.y = PI   # schaut zu mir
	await wait(0.3)
	var share := _hit_share(bot, 6.6)
	var far_spot := Vector3(0, 0.05, 22)
	bot.teleport(far_spot)
	await wait(0.1)
	var far_share := _hit_share(bot, 6.6)
	print("[bots] accuracy 6.6 hits %.0f %% at 20 m, %.0f %% at 40 m; 10 hits %.0f %%" % [
		share * 100.0, far_share * 100.0, _hit_share(bot, 10.0) * 100.0])
	check("accuracy 6.6 hits about 66 percent", share > 0.6 and share < 0.72)
	check("worse from far away", far_share < share - 0.15)
	check("accuracy 10 always hits", _hit_share(bot, 10.0) == 1.0)

	# Sehen
	bot.teleport(Vector3(0, 0.05, 42))
	await wait(0.1)
	check("sees me in front", bot.brain.can_see(me()))
	bot.rotation.y = 0.0
	await wait(0.1)
	check("does not see behind itself", not bot.brain.can_see(me()))
	bot.teleport(Vector3(12, 0.05, 16))
	me().teleport(Vector3(12, 0.05, -4))
	await wait(0.2)
	check("does not see through a house", not bot.brain.can_see(me()))

	var tag: Label3D = main.name_tags.tag_of(bot)
	await wait(0.4)
	check("no name through a house", not tag.visible)
	me().teleport(Vector3(0, 0.05, 62))
	bot.teleport(Vector3(0, 0.05, 54))
	await aim_at(bot.position + Vector3(4, 1.2, 0))
	await wait(0.4)
	check("name is see-through when in sight", tag.visible and tag.modulate.a > 0.5 and tag.modulate.a < 0.8)
	check("bots are named after their class", tag.text == "Soldier 1" \
			and rules.stats[-2].name == "Sniper 1" and rules.stats[-3].name == "Gunner 1")
	check("no outline without aiming", main.name_tags.aimed == null)
	await photo("0_name_in_sight")
	await aim_at(bot.position + Vector3.UP * 1.1)
	await wait(0.4)
	check("outline when aiming at a bot", main.name_tags.aimed == bot and is_equal_approx(tag.modulate.a, 1.0))
	await photo("0b_name_aimed")
	bot.teleport(Vector3(0, 0.05, 27))
	await aim_at(bot.position + Vector3.UP * 1.1)
	await wait(0.4)
	await photo("0c_name_far")
	bot.teleport(Vector3(12, 0.05, 16))
	me().teleport(Vector3(12, 0.05, -4))
	await wait(0.2)

	# Weg um das Haus herum
	var map := bot.get_world_3d().navigation_map
	check("paths are ready", await wait_for(func() -> bool:
		return NavigationServer3D.map_get_path(map, bot.position, me().position, true).size() > 2, 8.0))
	var path := NavigationServer3D.map_get_path(map, bot.position, me().position, true)
	var length := 0.0
	for i in range(1, path.size()):
		length += path[i - 1].distance_to(path[i])
	print("[bots] path around the house %.1f m, straight line %.1f m" % [length, bot.position.distance_to(me().position)])
	check("path leads around the house", length > bot.position.distance_to(me().position) + 0.5)
	# Die ersten Sekunden nach dem Einstieg laesst er mich in Ruhe.
	await wait_for(func() -> bool: return bot.brain._is_valid(me()), 4.0)
	bot.brain.alert(me())
	bot.set_physics_process(true)
	check("bot runs around the house and finds me",
			await wait_for(func() -> bool: return bot.brain.sees_target, 8.0))
	bot.set_physics_process(false)

	# Kampf im Freien
	me().teleport(Vector3(0, 0.05, 62))
	bot.teleport(Vector3(0, 0.05, 45))
	bot.rotation.y = PI
	bot.brain.reset()
	rules.stats[1].hp = 100
	await aim_at(bot.position + Vector3.UP * 1.2)
	await wait(0.2)
	var began := Time.get_ticks_msec()
	bot.set_physics_process(true)
	await wait_for(func() -> bool: return rules.stats[1].hp < 100, 6.0)
	var first := (Time.get_ticks_msec() - began) / 1000.0
	await photo("1_bot_attacks")
	check("bot hits me, but not instantly", first > 0.35 and first < 6.0)
	await wait_for(func() -> bool: return rules.stats[1].hp <= 0, 20.0)
	print("[bots] first hit after %.2f s, out after %.2f s" % [first, (Time.get_ticks_msec() - began) / 1000.0])
	check("bot can eliminate me", rules.stats[1].hp <= 0 and rules.stats[-1].points == 1)
	await photo("2_eliminated")
	check("I come back", await wait_for(func() -> bool: return rules.stats[1].hp > 0, 5.0))
	bot.teleport(me().position + Vector3(6, 0, 6))
	await wait(1.8)
	check("a moment of peace after coming back", rules.stats[1].hp == 100)

	# Sitze ich im Hubschrauber, lassen sie mich in Ruhe, auch wenn ich schiesse.
	bot.set_physics_process(false)
	var heli: Helicopter = get_tree().get_nodes_in_group("helicopters")[0]
	await wait(1.5)   # Die Schonzeit nach dem Einstieg soll hier nicht der Grund sein.
	me().teleport(heli.position + Vector3(3, 0.1, 0))
	await wait(0.2)
	heli.request_enter.rpc_id(1)
	check("I sit in the helicopter", await wait_for(func() -> bool: return heli.pilot == 1, 2.0))
	bot.teleport(heli.position + Vector3(0, 0.1, 14))
	bot.rotation.y = 0.0   # schaut zum Hubschrauber
	bot.brain.reset()
	bot.brain.alert(heli)
	bot.set_physics_process(true)
	var heli_hp := heli.hp
	await wait(2.5)
	check("bots do not attack helicopters", bot.brain.target == null and heli.hp == heli_hp)
	heli.request_exit.rpc_id(1)
	await wait_for(func() -> bool: return heli.pilot == 0, 2.0)

	# Alle drei zusammen, einfach laufen lassen: keine Fehler, keiner haengt fest
	me().teleport(Vector3(0, 0.05, 74))
	var ways := {}
	for id in [-1, -2, -3]:
		rules.get_player(id).teleport(Vector3(id * 6.0, 0.1, -30))
		rules.get_player(id).brain.reset()
		rules.get_player(id).set_physics_process(true)
		ways[id] = 0.0
	for step in 40:
		var before := {}
		for id: int in ways:
			before[id] = rules.get_player(id).position
		await wait(0.1)
		for id: int in ways:
			ways[id] += before[id].distance_to(rules.get_player(id).position)
	print("[bots] walked in 4 s: ", ways)
	check("all bots move around", ways.values().all(func(way: float) -> bool: return way > 6.0))
	check("bots leave each other alone", rules.stats[-2].outs == 0 and rules.stats[-3].outs == 0)


## Trifft ein Strahl zwischen zwei Punkten Berg oder Haus?
func _blocked(from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to)
	var hit := rules.world.get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and hit.collider is StaticBody3D


func _host_village() -> void:
	await photo("0_menu")
	var began := Time.get_ticks_msec()
	main._on_host()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var map := rules.world.map as VillageMap
	check("village is loaded", map != null)
	print("[village] %d houses, %d triangles, %d ms to host" % [
		map.houses, map.triangles, Time.get_ticks_msec() - began])
	await wait(0.6)
	check("standing on the ground", me().is_on_floor() and absf(me().position.y) < 0.3)

	# Alle Startplaetze sind frei
	var space := me().get_world_3d().direct_space_state
	var body := CapsuleShape3D.new()
	body.radius = 0.4
	body.height = 1.8
	var blocked := []
	for spawn: Vector3 in map.blue_spawns + map.red_spawns + map.bot_spawns:
		for x: float in [-2.0, 0.0, 2.0]:
			for z: float in [-2.0, 0.0, 2.0]:
				var query := PhysicsShapeQueryParameters3D.new()
				query.shape = body
				query.transform.origin = spawn + Vector3(x, 1.0, z)
				for hit in space.intersect_shape(query):
					if hit.collider is StaticBody3D:
						blocked.append(spawn + Vector3(x, 0, z))
	check("all spawns are free", blocked.is_empty())
	if not blocked.is_empty():
		print("[village] blocked: ", blocked)

	# Wege: von Lager zu Lager und in die wichtigen Orte
	var nav := me().get_world_3d().navigation_map
	began = Time.get_ticks_msec()
	check("paths are ready", await wait_for(func() -> bool:
		return NavigationServer3D.map_get_path(nav, Vector3(-62, 0, 0), Vector3(62, 0, 0), true).size() > 1, 20.0))
	print("[village] paths ready after %.1f s" % ((Time.get_ticks_msec() - began) / 1000.0))
	for spot: Array in [["red camp", Vector3(62, 0, 0)], ["church", Vector3(0, 0, -28)], ["arena", Vector3(0, 0, 63)],
			["house", Vector3(21, 0, -10)], ["temple hall", Vector3(0, 0, 21)], ["vineyard", Vector3(20, 0, -66)]]:
		var path := NavigationServer3D.map_get_path(nav, Vector3(-62, 0, 0), spot[1], true)
		check("way to the %s" % spot[0], path.size() > 0 and path[-1].distance_to(spot[1]) < 1.5)

	# Hinter dem Berg ist ein Hubschrauber sicher
	var seen := 0
	for x: float in [-45.0, -20.0, 0.0, 20.0, 45.0, 60.0]:
		for z: float in [-30.0, 0.0, 30.0]:
			for heli_z: float in [-45.0, -30.0, 30.0, 45.0]:
				if not _blocked(Vector3(x, 1.6, z), Vector3(118, 9, heli_z)):
					seen += 1
	print("[village] helicopter behind the ridge seen from %d of 72 places" % seen)
	check("helicopter can hide behind the ridge", seen == 0)

	# Rundgang mit Fotos
	var view := Camera3D.new()
	add_child(view)
	view.make_current()
	ui._hud.hide()
	for shot: Array in [
		["1_overview", Vector3(70, 60, 95), Vector3(0, 0, -5)],
		["2_piazza", Vector3(12, 5, 14), Vector3(-3, 4, -14)],
		["3_street", Vector3(50, 2.2, 1), Vector3(0, 4, -2)],
		["4_temple", Vector3(-12, 4, 2), Vector3(3, 5, 26)],
		["5_arena", Vector3(-14, 13, 40), Vector3(0, 2, 66)],
		["6_aqueduct", Vector3(26, 7, -84), Vector3(-10, 6, -40)],
		["7_camp", Vector3(-72, 7, 14), Vector3(-45, 2, -8)],
		["8_valley", Vector3(122, 12, 60), Vector3(110, 6, -20)],
		["9_alley", Vector3(38.5, 1.8, 17.4), Vector3(15, 3, 17.6)],
		["9b_inside", Vector3(18.5, 1.7, 12.5), Vector3(22, 1.5, 6)],
		["9c_above", Vector3(0, 190, 1), Vector3.ZERO],
	]:
		view.look_at_from_position(shot[1], shot[2])
		await wait(0.12)
		await photo(shot[0])
	ui._hud.show()
	me().camera.make_current()

	check("client was here", await wait_for(func() -> bool: return human_ids().size() == 2, 10.0))

	# Bots im Dorf: laufen sie wirklich herum?
	var ways := {}
	BotBrain.attack = true
	me().teleport(Vector3(-124, 0.3, 0))
	for id in [-1, -2, -3]:
		ways[id] = 0.0
	for step in 50:
		var before := {}
		for id: int in ways:
			before[id] = rules.get_player(id).position
		await wait(0.1)
		for id: int in ways:
			ways[id] += before[id].distance_to(rules.get_player(id).position)
	print("[village] bots walked in 5 s: ", ways)
	check("bots walk through the village", ways.values().all(func(way: float) -> bool: return way > 8.0))
	print("[village] frames per second: %d" % Engine.get_frames_per_second())
	BotBrain.attack = false

	# Fliegen: einsteigen und abheben
	var heli: Helicopter = rules.world.get_node("Heli1")
	me().teleport(heli.position + Vector3(3, 0.1, 0))
	await wait(0.2)
	heli.request_enter.rpc_id(1)
	check("helicopter waits in the camp", await wait_for(func() -> bool: return heli.pilot == 1, 2.0))
	hold("jump")
	await wait(3.5)
	let_go("jump")
	check("helicopter takes off", heli.position.y > 8.0)
	await photo("a_flying")


func _client_village() -> void:
	check("starts with the other map", rules.world.map is TrainingMap)
	await wait(3.0)
	main._on_join("127.0.0.1")
	check("client joined", await wait_for(func() -> bool: return me() != null, 10.0))
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	check("host sent the village", rules.world.map is VillageMap)
	await wait(1.0)
	check("client stands on the ground", me().is_on_floor() and absf(me().position.y) < 0.3)
	check("client starts in the red camp", me().position.x > 55.0)
	await photo("1_red_camp")
	print("[village client] frames per second: %d" % Engine.get_frames_per_second())
	await wait(4.0)   # Vor dem Host gehen, sonst laedt das Spiel das Menue neu.


## Hier tritt die fertige .exe bei: ToonShooter.exe -- --port=7810 --join=ADRESSE
func _host_exe() -> void:
	main._on_host()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	check("exe joined", await wait_for(func() -> bool: return human_ids().size() == 2, 30.0))
	if failed:
		return
	var other: int = human_ids().filter(func(id: int) -> bool: return id != 1)[0]
	await wait(3.0)
	var guest := rules.get_player(other)
	print("[exe] guest stands at ", guest.position)
	check("exe player stands in the red camp", guest.position.x > 55.0 and absf(guest.position.y) < 0.3)
	me().teleport(guest.position + Vector3(4, 0.1, 0))
	await wait(0.2)
	await aim_at(guest.position + Vector3.UP)
	await photo("1_guest")
	await wait(1.0)
	check("exe player is still there", rules.stats.has(other))
