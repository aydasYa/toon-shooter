class_name GameUI
extends CanvasLayer
## Alles, was flach auf dem Bildschirm liegt: Menue, Fadenkreuz, Leben, Punkte.

signal host_pressed
signal join_pressed(address: String)
signal leave_pressed

var _menu: Control
var _hud: Control
var _pause: Control
var _settings: Control
var _status: Label
var _name_field: LineEdit
var _address_field: LineEdit
var _class_choice: OptionButton
var _map_choice: OptionButton
var _crosshair: Crosshair
var _debug: Label
var _debug_on := false
var _heli: Helicopter            # Der Hubschrauber, den man selbst fliegt
var _health: ProgressBar
var _scores: Label
var _news: Label
var _hint: Label
var _heli_panel: VBoxContainer
var _heli_text: Label
var _heat_bar: ProgressBar
var _heat_fill: StyleBoxFlat
var _weapon_text: Label
var _stamina: ProgressBar
var _stamina_fill: StyleBoxFlat
var _scope: ColorRect
var _in_game := false

@onready var rules: Rules = $"../Rules"


func _ready() -> void:
	_build_menu()
	_build_hud()
	_build_pause()
	_build_settings()
	_hud.hide()
	_pause.hide()
	_settings.hide()
	rules.stats_changed.connect(_update_stats)
	rules.hit_confirmed.connect(_show_hit)
	rules.eliminated.connect(_show_elimination)


func show_game() -> void:
	_in_game = true
	_menu.hide()
	_hud.show()


func show_hint(text: String) -> void:
	_hint.text = text


## Anzeige unten rechts: Zustand, Raketen und Hitze. null = kein Hubschrauber.
func show_heli(heli: Helicopter) -> void:
	_heli_panel.visible = heli != null
	_crosshair.heli_mode = heli != null
	_debug.visible = _debug_on and heli != null
	_heli = heli
	if heli == null:
		return
	if _debug.visible:
		_debug.text = heli.flight.debug_text(heli.velocity, heli.rotation.y)
	var weapons := heli.weapons
	var gun := "OVERHEATED!" if weapons.overheated else "MINIGUN"
	var rockets := "ROCKETS %d / %d" % [weapons.rockets, HeliWeapons.MAX_ROCKETS]
	# Der Pfeil zeigt, was gerade ausgewaehlt ist.
	if weapons.rockets_selected:
		rockets = "> " + rockets
	else:
		gun = "> " + gun
	_heli_text.text = "HELICOPTER %d %%\n%s\n%s" % [
		roundi(100.0 * heli.hp / Helicopter.MAX_HP), rockets, gun]
	_heat_bar.value = weapons.heat
	# Von Gelb nach Rot, je heisser die Waffe ist.
	_heat_fill.bg_color = Color("f2c230").lerp(Color("e0332b"),
			1.0 if weapons.overheated else weapons.heat)


## Der Ring liegt dort im Bild, wohin die Waffe gerade wirklich zeigt.
## Bei jedem Bild neu, sonst wuerde er beim Drehen zittern.
func _process(_delta: float) -> void:
	if _heli == null:
		return
	var camera := _heli.rig.camera
	var direction := _heli.gun_direction().rotated(Vector3.UP, _heli.smooth_offset().basis.get_euler().y)
	var far := camera.global_position + direction * 100.0
	if not camera.is_position_behind(far):
		_crosshair.ring_offset = camera.unproject_position(far) - _crosshair.size / 2.0
	# So gross wie die Streuung, damit alle Schuesse im Ring landen (auch beim Zoomen).
	var pixels := _crosshair.size.y / 2.0 / tan(deg_to_rad(camera.fov / 2.0))
	_crosshair.ring_radius = tan(deg_to_rad(_heli.weapons.spread())) * pixels


## Waffe und Schuss unten rechts. null = nichts anzeigen.
func show_weapon(weapons: PlayerWeapons) -> void:
	_weapon_text.visible = weapons != null
	if weapons == null:
		return
	var text := "%d / %d" % [weapons.ammo, Weapons.MAGAZINE]
	if weapons.knife_out:
		text = "UNLIMITED"
	elif weapons.reload_progress() >= 0.0:
		text = "RELOADING %d %%" % roundi(weapons.reload_progress() * 100.0)
	_weapon_text.text = "GRENADES %d / %d\n%s\n%s" % [
		weapons.grenades, PlayerWeapons.MAX_GRENADES, weapons.current_data().name, text]


func show_stamina(amount: float, exhausted: bool) -> void:
	_stamina.value = amount
	_stamina_fill.bg_color = Color("e0332b") if exhausted else Color("f2c230")


func show_aim(scope: bool, crosshair: bool) -> void:
	_scope.visible = scope
	_crosshair.show_dot = crosshair


func pulse_crosshair() -> void:
	_crosshair.pulse()


func show_status(text: String) -> void:
	_status.text = text


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug"):
		_debug_on = not _debug_on
	if not event.is_action_pressed("pause"):
		return
	if _settings.visible:
		_close_settings()
	elif _in_game:
		_set_pause(not _pause.visible)


func _set_pause(paused: bool) -> void:
	_pause.visible = paused
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_CAPTURED


func _open_settings() -> void:
	_menu.hide()
	_pause.hide()
	_settings.show()


## Zurueck dorthin, wo man herkam: Pause-Menue oder Hauptmenue.
func _close_settings() -> void:
	Settings.save()
	_settings.hide()
	if _in_game:
		_pause.show()
	else:
		_menu.show()


# --- Anzeige aktualisieren ---

func _update_stats() -> void:
	var own: Dictionary = rules.stats.get(multiplayer.get_unique_id(), {})
	if not own.is_empty():
		_health.max_value = Classes.LIST[own.class_id].hp
		_health.value = own.hp
	var lines := PackedStringArray(["Eliminations / Outs"])
	for id: int in rules.stats:
		if id < 0:
			continue   # Uebungsgegner gehoeren nicht in die Tabelle.
		var entry: Dictionary = rules.stats[id]
		lines.append("[%s] %s   %d / %d" % [
			Classes.TEAM_NAMES[entry.team], entry.name, entry.points, entry.outs])
	_scores.text = "\n".join(lines)


func _show_elimination(winner: String, loser: String) -> void:
	var text := "%s eliminated %s" % [winner, loser]
	if winner.is_empty():
		text = "%s crashed" % loser
	_news.text = text
	await get_tree().create_timer(3.0).timeout
	# Nur loeschen, wenn inzwischen keine neuere Meldung da steht.
	if _news.text == text:
		_news.text = ""


func _show_hit(out: bool) -> void:
	Sfx.play("hit", -2.0 if out else -6.0)
	_crosshair.hit(out)


# --- Aufbau ---

func _build_menu() -> void:
	var box := _centered_box()
	_menu = _full_screen()
	var shade := ColorRect.new()   # Dunkler Hintergrund, damit man alles gut lesen kann.
	shade.color = Color("15151c99")
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(shade)
	box.get_parent().reparent(_menu)
	box.add_child(_label("TOON SHOOTER", 52))
	_name_field = _field("Your name", "")
	box.add_child(_name_field)
	_class_choice = OptionButton.new()
	_class_choice.custom_minimum_size = Vector2(0, 42)
	for data in Classes.LIST:
		_class_choice.add_item("Class: " + data.name)
	box.add_child(_class_choice)
	_map_choice = OptionButton.new()
	_map_choice.custom_minimum_size = Vector2(0, 42)
	for map_name in World.MAP_NAMES:
		_map_choice.add_item("Map: " + map_name)
	_map_choice.selected = Net.map_id
	box.add_child(_map_choice)
	box.add_child(_button("Host game", _on_host))
	_address_field = _field("Host address", "127.0.0.1")
	box.add_child(_address_field)
	box.add_child(_button("Join game", _on_join))
	box.add_child(_button("Settings", _open_settings))
	_status = _label("", 18)
	box.add_child(_status)


func _build_hud() -> void:
	_hud = _full_screen()
	_scope = ColorRect.new()
	_scope.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scope.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scope.material = ShaderMaterial.new()
	_scope.material.shader = load("res://shaders/scope.gdshader")
	_scope.hide()
	_hud.add_child(_scope)
	_crosshair = Crosshair.new()
	_crosshair.set_anchors_preset(Control.PRESET_FULL_RECT)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_crosshair)
	_debug = _label("", 16)
	_debug.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_place(_debug, Control.PRESET_TOP_LEFT)
	_debug.grow_horizontal = Control.GROW_DIRECTION_END
	_debug.hide()
	_health = ProgressBar.new()
	_health.custom_minimum_size = Vector2(280, 30)
	_health.add_theme_stylebox_override("background", _bar_style(Color("15151ccc")))
	_health.add_theme_stylebox_override("fill", _bar_style(Color("3fae49")))
	_place(_health, Control.PRESET_BOTTOM_LEFT)
	_stamina = ProgressBar.new()
	_stamina.max_value = 1.0
	_stamina.step = 0.001
	_stamina.show_percentage = false
	_stamina.custom_minimum_size = Vector2(280, 12)
	_stamina_fill = _bar_style(Color("f2c230"))
	_stamina.add_theme_stylebox_override("background", _bar_style(Color("15151ccc")))
	_stamina.add_theme_stylebox_override("fill", _stamina_fill)
	_place(_stamina, Control.PRESET_BOTTOM_LEFT)
	_stamina.offset_top -= 38.0   # Ueber der Lebensanzeige
	_stamina.offset_bottom -= 38.0
	_weapon_text = _label("", 24)
	_weapon_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_place(_weapon_text, Control.PRESET_BOTTOM_RIGHT)
	_weapon_text.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_scores = _label("", 20)
	_place(_scores, Control.PRESET_TOP_RIGHT)
	_news = _label("", 24)
	_place(_news, Control.PRESET_CENTER_TOP)
	_hint = _label("", 16)
	_place(_hint, Control.PRESET_CENTER_BOTTOM)
	# Etwas hoeher, damit der lange Text nicht auf der Lebensanzeige liegt.
	_hint.offset_top -= 44.0
	_hint.offset_bottom -= 44.0
	_build_heli_panel()


func _build_heli_panel() -> void:
	_heli_panel = VBoxContainer.new()
	_heli_text = _label("", 20)
	_heli_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_heli_panel.add_child(_heli_text)
	_heat_bar = ProgressBar.new()
	_heat_bar.max_value = 1.0
	_heat_bar.step = 0.001
	_heat_bar.show_percentage = false
	_heat_bar.custom_minimum_size = Vector2(240, 18)
	_heat_fill = _bar_style(Color("f2c230"))
	_heat_bar.add_theme_stylebox_override("background", _bar_style(Color("15151ccc")))
	_heat_bar.add_theme_stylebox_override("fill", _heat_fill)
	_heli_panel.add_child(_heat_bar)
	_place(_heli_panel, Control.PRESET_BOTTOM_RIGHT)
	_heli_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_heli_panel.hide()


func _build_pause() -> void:
	var box := _centered_box()
	_pause = box.get_parent()
	box.add_child(_label("Paused", 40))
	box.add_child(_button("Resume", _set_pause.bind(false)))
	box.add_child(_button("Settings", _open_settings))
	box.add_child(_button("Leave game", leave_pressed.emit))


func _build_settings() -> void:
	_settings = _full_screen()
	var shade := ColorRect.new()
	shade.color = Color("15151cd9")
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_settings.add_child(shade)
	var box := _centered_box()
	box.get_parent().reparent(_settings)
	box.add_child(_label("Settings", 40))
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 60)
	box.add_child(columns)

	var sound := _column(columns, "Sound")
	_add_volume(sound, "Master volume", "rifle", Settings.volume_master,
			func(value: float) -> void: Settings.volume_master = value)
	_add_volume(sound, "Weapons", "rifle", Settings.volume_weapons,
			func(value: float) -> void: Settings.volume_weapons = value)
	_add_volume(sound, "Steps & effects", "magazine_in", Settings.volume_effects,
			func(value: float) -> void: Settings.volume_effects = value)

	var controls := _column(columns, "Controls")
	_add_slider(controls, "Mouse sensitivity", Settings.mouse_sensitivity,
			func(value: float) -> void: Settings.mouse_sensitivity = value)
	_add_slider(controls, "Helicopter sensitivity", Settings.heli_sensitivity,
			func(value: float) -> void: Settings.heli_sensitivity = value)
	_add_switch(controls, "Invert mouse up/down (on foot)", Settings.invert_foot,
			func(value: bool) -> void: Settings.invert_foot = value)
	_add_switch(controls, "Invert mouse up/down (helicopter)", Settings.invert_heli,
			func(value: bool) -> void: Settings.invert_heli = value)
	box.add_child(_button("Back", _close_settings))


func _column(parent: Container, title: String) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(340, 0)
	column.add_theme_constant_override("separation", 10)
	column.add_child(_label(title, 26))
	parent.add_child(column)
	return column


func _on_host() -> void:
	_remember_choices()
	host_pressed.emit()


func _on_join() -> void:
	_remember_choices()
	join_pressed.emit(_address_field.text.strip_edges())


func _remember_choices() -> void:
	Net.class_id = _class_choice.selected
	Net.map_id = _map_choice.selected
	if not _name_field.text.strip_edges().is_empty():
		Net.player_name = _name_field.text


func _full_screen() -> Control:
	var control := Control.new()
	control.set_anchors_preset(Control.PRESET_FULL_RECT)
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(control)
	return control


func _centered_box() -> VBoxContainer:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(340, 0)
	box.add_theme_constant_override("separation", 12)
	center.add_child(box)
	return box


func _place(control: Control, preset: Control.LayoutPreset) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(control)
	control.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, 24)
	control.grow_horizontal = Control.GROW_DIRECTION_BOTH
	if preset in [Control.PRESET_TOP_RIGHT, Control.PRESET_BOTTOM_RIGHT]:
		control.grow_horizontal = Control.GROW_DIRECTION_BEGIN


## Schieberegler mit Beschriftung. "apply" bekommt bei jeder Aenderung den neuen Wert.
func _add_slider(box: Container, text: String, value: float, apply: Callable) -> void:
	var label := _label("%s: %.1f" % [text, value], 18)
	box.add_child(label)
	var slider := HSlider.new()
	slider.min_value = 0.2
	slider.max_value = 3.0
	slider.step = 0.1
	slider.value = value
	slider.custom_minimum_size = Vector2(0, 28)
	slider.value_changed.connect(func(new_value: float) -> void:
		label.text = "%s: %.1f" % [text, new_value]
		apply.call(new_value)
		Settings.save())
	box.add_child(slider)


## Lautstaerke von 0 bis 100 %. Beim Loslassen hoert man eine Probe.
func _add_volume(box: Container, text: String, sample: String, value: float, apply: Callable) -> void:
	var label := _label("%s: %d %%" % [text, roundi(value * 100.0)], 18)
	box.add_child(label)
	var slider := HSlider.new()
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = value
	slider.custom_minimum_size = Vector2(0, 28)
	slider.value_changed.connect(func(new_value: float) -> void:
		label.text = "%s: %d %%" % [text, roundi(new_value * 100.0)]
		apply.call(new_value)
		Sfx.apply_volumes())
	slider.drag_ended.connect(func(_changed: bool) -> void:
		Settings.save()
		Sfx.play(sample, -6.0))
	box.add_child(slider)


func _add_switch(box: Container, text: String, value: bool, apply: Callable) -> void:
	var button := CheckButton.new()
	button.text = text
	button.button_pressed = value
	button.toggled.connect(func(new_value: bool) -> void:
		apply.call(new_value)
		Settings.save())
	box.add_child(button)


func _bar_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(6)
	return style


func _label(text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_outline_color", Color("15151c"))
	label.add_theme_constant_override("outline_size", 8)
	return label


func _button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 46)
	button.pressed.connect(action)
	return button


func _field(hint: String, text: String) -> LineEdit:
	var field := LineEdit.new()
	field.placeholder_text = hint
	field.text = text
	field.max_length = 64
	field.custom_minimum_size = Vector2(0, 42)
	return field
