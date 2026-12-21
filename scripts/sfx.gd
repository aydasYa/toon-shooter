extends Node
## Soundeffekte. Alle Klaenge werden beim Start selbst berechnet, es gibt keine Sounddateien.
## Ein Knall ist vor allem Rauschen, das schnell leiser wird, plus ein tiefer "Bumm"-Ton.

const RATE := 22050

var _sounds := {}


func _ready() -> void:
	# _bang(Laenge, wie schnell leiser, wie dumpf 0-1, Bumm-Tonhoehe, Bumm-Staerke)
	_sounds["rifle"] = _bang(0.28, 22.0, 0.45, 130.0, 0.7)
	_sounds["sniper"] = _bang(0.9, 7.0, 0.3, 75.0, 1.0)
	_sounds["mg"] = _bang(0.22, 26.0, 0.3, 100.0, 0.9)
	_sounds["minigun"] = _bang(0.16, 32.0, 0.5, 150.0, 0.6)
	_sounds["explosion"] = _bang(1.5, 3.2, 0.08, 45.0, 1.0)
	_sounds["rocket"] = _whoosh(0.7, 0.25)
	_sounds["throw"] = _whoosh(0.22, 0.6)
	_sounds["knife_hit"] = _click([0.0], 900.0, 0.16)
	_sounds["hit"] = _click([0.0], 1500.0, 0.07)
	_sounds["empty"] = _click([0.0], 2200.0, 0.05)
	_sounds["magazine_out"] = _click([0.0, 0.07], 700.0, 0.2)
	_sounds["magazine_in"] = _click([0.0, 0.16, 0.24], 1000.0, 0.4)
	_sounds["step"] = _bang(0.09, 45.0, 0.12, 90.0, 0.5)


## Klang an einem Ort in der Welt: weiter weg = leiser.
func play_at(sound: String, pos: Vector3, volume_db := 0.0) -> void:
	var player := AudioStreamPlayer3D.new()
	player.stream = _sounds[sound]
	player.volume_db = volume_db
	player.unit_size = 14.0
	player.max_distance = 180.0
	player.pitch_scale = randf_range(0.94, 1.06)   # Damit nicht jeder Schuss gleich klingt.
	add_child(player)
	player.global_position = pos
	player.finished.connect(player.queue_free)
	player.play()


## Klang nur fuer den eigenen Spieler, zum Beispiel ein Treffer.
func play(sound: String, volume_db := 0.0) -> void:
	var player := AudioStreamPlayer.new()
	player.stream = _sounds[sound]
	player.volume_db = volume_db
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()


func _bang(length: float, decay: float, bright: float, tone: float, boom: float) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	var smooth := 0.0
	for i in int(length * RATE):
		var t := float(i) / RATE
		smooth = lerpf(smooth, randf_range(-1.0, 1.0), bright)
		var crack := smooth * exp(-decay * t) * 1.6
		# Der Ton rutscht nach unten ab, das klingt nach Wucht.
		var thump := sin(TAU * tone * (t - 0.9 * t * t)) * exp(-decay * 0.7 * t) * boom
		samples.append(tanh((crack + thump) * 1.6))
	return _to_stream(samples)


func _whoosh(length: float, bright: float) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	var smooth := 0.0
	for i in int(length * RATE):
		var t := float(i) / (length * RATE)
		smooth = lerpf(smooth, randf_range(-1.0, 1.0), bright * (0.3 + 0.7 * sin(t * PI)))
		samples.append(smooth * sin(t * PI) * 0.9)
	return _to_stream(samples)


## Kurze metallische Klicks zu den angegebenen Zeiten.
func _click(times: Array, tone: float, length: float) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	for i in int(length * RATE):
		var value := 0.0
		for start: float in times:
			var t := float(i) / RATE - start
			if t >= 0.0:
				value += (sin(TAU * tone * t) * 0.5 + randf_range(-0.5, 0.5)) * exp(-60.0 * t)
		samples.append(clampf(value, -1.0, 1.0) * 0.8)
	return _to_stream(samples)


func _to_stream(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 30000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = bytes
	return stream
