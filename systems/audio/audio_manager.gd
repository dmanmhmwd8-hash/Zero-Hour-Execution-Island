extends Node
## AudioManager: small procedural sound engine (tones generated at runtime)
## and layered ambience. Volumes follow the save settings.

const SAMPLE_RATE: int = 22050

var _players: Array[AudioStreamPlayer] = []
var _music_players: Array[AudioStreamPlayer] = []
var _cache: Dictionary = {}
var _music_playing: String = ""


func _ready() -> void:
	for i in 6:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_players.append(p)
	for i in 2:
		var m := AudioStreamPlayer.new()
		m.bus = "Master"
		add_child(m)
		_music_players.append(m)
	apply_volumes()


func apply_volumes() -> void:
	var master := float(SaveSystem.settings.get("master_volume", 1.0))
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master, 0.0001)))
	# Dedicated buses are optional; if they exist, apply the group volumes.
	for idx in range(1, AudioServer.bus_count):
		var bus_name := AudioServer.get_bus_name(idx)
		var key := ""
		match bus_name:
			"Music": key = "music_volume"
			"SFX": key = "sfx_volume"
			"Ambience": key = "ambience_volume"
		if key != "":
			var v := float(SaveSystem.settings.get(key, 1.0))
			AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(v, 0.0001)))


func _tone(freq: float, duration: float, volume: float = 0.5, sweep_to: float = 0.0, noise: float = 0.0) -> AudioStreamWAV:
	var key := "%s_%s_%s_%s_%s" % [freq, duration, volume, sweep_to, noise]
	if _cache.has(key):
		return _cache[key]
	var count := int(SAMPLE_RATE * duration)
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var phase := 0.0
	for i in count:
		var t := float(i) / float(count)
		var f := lerpf(freq, sweep_to, t) if sweep_to > 0.0 else freq
		phase += TAU * f / float(SAMPLE_RATE)
		var env := minf(1.0, t * 12.0) * minf(1.0, (1.0 - t) * 6.0)
		var s := sin(phase) * (1.0 - noise) + rng.randf_range(-1.0, 1.0) * noise
		var v := int(clampf(s * env * volume, -1.0, 1.0) * 32767.0)
		bytes.encode_s16(i * 2, v)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = bytes
	stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	_cache[key] = stream
	return stream


func play(sfx: String, volume_db: float = 0.0) -> void:
	var stream: AudioStreamWAV = null
	match sfx:
		"pickup":
			stream = _tone(660.0, 0.12, 0.45, 990.0)
		"drop":
			stream = _tone(260.0, 0.14, 0.4, 150.0)
		"door":
			stream = _tone(110.0, 0.35, 0.5, 70.0, 0.35)
		"alarm":
			stream = _tone(720.0, 0.45, 0.4, 500.0)
		"win":
			stream = _tone(440.0, 1.1, 0.45, 880.0)
		"fail":
			stream = _tone(300.0, 0.9, 0.5, 90.0)
		"hit":
			stream = _tone(140.0, 0.2, 0.55, 60.0, 0.6)
		"water":
			stream = _tone(90.0, 0.6, 0.35, 60.0, 0.85)
		"click":
			stream = _tone(1200.0, 0.05, 0.35)
		"interact":
			stream = _tone(520.0, 0.09, 0.35, 640.0)
		"revive":
			stream = _tone(392.0, 0.4, 0.4, 784.0)
		_:
			stream = _tone(440.0, 0.08, 0.25)
	for p in _players:
		if not p.playing:
			p.stream = stream
			p.volume_db = volume_db
			p.play()
			return


func play_music(track: String) -> void:
	if _music_playing == track:
		return
	_music_playing = track
	var base := 55.0
	var dur := 4.0
	match track:
		"planning": base = 55.0
		"escape": base = 73.42
		"chase": base = 98.0
		"sea": base = 65.41
		"win": base = 110.0
		"fail": base = 41.2
		"menu": base = 49.0
	var stream := _drone(base, dur)
	for i in _music_players.size():
		var m := _music_players[i]
		if i == 0:
			m.stream = stream
			m.volume_db = -14.0
			m.play()
		else:
			m.stop()


func stop_music() -> void:
	_music_playing = ""
	for m in _music_players:
		m.stop()


func _drone(base: float, duration: float) -> AudioStreamWAV:
	var key := "drone_%s_%s" % [base, duration]
	if _cache.has(key):
		return _cache[key]
	var count := int(SAMPLE_RATE * duration)
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var fade := minf(1.0, minf(t * 2.0, (duration - t) * 2.0))
		var s := sin(TAU * base * t) * 0.5 + sin(TAU * base * 1.5 * t) * 0.2 + sin(TAU * base * 2.01 * t) * 0.1
		var v := int(clampf(s * fade * 0.5, -1.0, 1.0) * 32767.0)
		bytes.encode_s16(i * 2, v)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = bytes
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = count
	_cache[key] = stream
	return stream
