extends Node
## AudioManager: audio engine with three buses (Music, SFX, Ambience).
## Uses the HD cinematic pack from AssetLibrary when it is present, and
## falls back to procedural tones and drones when it is not.

const SAMPLE_RATE: int = 22050
const BUS_NAMES: Array[String] = ["Music", "SFX", "Ambience"]
const FADE_SPEED_DB: float = 26.0
const MUSIC_VOLUME_DB: float = -7.0
const AMBIENCE_VOLUME_DB: float = -13.0
## Fallback drone parameters for every music track (base frequency, duration).
const MUSIC_DRONES: Dictionary = {
	"menu": {"base": 49.0, "dur": 4.0},
	"planning": {"base": 55.0, "dur": 4.0},
	"escape": {"base": 73.42, "dur": 4.0},
	"chase": {"base": 98.0, "dur": 4.0},
	"sea": {"base": 65.41, "dur": 4.0},
	"win": {"base": 110.0, "dur": 4.0},
	"fail": {"base": 41.2, "dur": 4.0},
}
const SFX_NAMES: Array[String] = [
	"pickup", "drop", "door", "alarm", "win", "fail", "hit", "water", "click",
	"interact", "revive", "footstep", "thunder", "splash", "seagull", "siren", "switch",
]

var _players: Array[AudioStreamPlayer] = []
var _music_players: Array[AudioStreamPlayer] = []
var _ambience_player: AudioStreamPlayer = null
var _cache: Dictionary = {}
var _music_playing: String = ""
var _music_active: int = 0
var _ambience_name: String = ""
var _ambience_target_db: float = -80.0


func _ready() -> void:
	_ensure_buses()
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_players.append(p)
	for i in 2:
		var m := AudioStreamPlayer.new()
		m.bus = "Music"
		m.volume_db = -80.0
		add_child(m)
		_music_players.append(m)
	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.bus = "Ambience"
	_ambience_player.volume_db = -80.0
	add_child(_ambience_player)
	apply_volumes()


func _ensure_buses() -> void:
	for bus_name in BUS_NAMES:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")


func has_bus(bus_name: String) -> bool:
	return AudioServer.get_bus_index(bus_name) != -1


func apply_volumes() -> void:
	var master := float(SaveSystem.settings.get("master_volume", 1.0))
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master, 0.0001)))
	var keys: Dictionary = {"Music": "music_volume", "SFX": "sfx_volume", "Ambience": "ambience_volume"}
	for bus_name in keys:
		var idx := AudioServer.get_bus_index(bus_name)
		if idx != -1:
			var v := float(SaveSystem.settings.get(keys[bus_name], 1.0))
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


func _sfx_stream(sfx: String) -> AudioStreamWAV:
	match sfx:
		"pickup":
			return _tone(660.0, 0.12, 0.45, 990.0)
		"drop":
			return _tone(260.0, 0.14, 0.4, 150.0)
		"door":
			return _tone(110.0, 0.35, 0.5, 70.0, 0.35)
		"alarm":
			return _tone(720.0, 0.45, 0.4, 500.0)
		"win":
			return _tone(440.0, 1.1, 0.45, 880.0)
		"fail":
			return _tone(300.0, 0.9, 0.5, 90.0)
		"hit":
			return _tone(140.0, 0.2, 0.55, 60.0, 0.6)
		"water":
			return _tone(90.0, 0.6, 0.35, 60.0, 0.85)
		"click":
			return _tone(1200.0, 0.05, 0.35)
		"interact":
			return _tone(520.0, 0.09, 0.35, 640.0)
		"revive":
			return _tone(392.0, 0.4, 0.4, 784.0)
		"footstep":
			return _tone(95.0, 0.09, 0.3, 55.0, 0.7)
		"thunder":
			return _tone(58.0, 1.4, 0.5, 34.0, 0.9)
		"splash":
			return _tone(180.0, 0.35, 0.3, 520.0, 0.9)
		"seagull":
			return _tone(1500.0, 0.3, 0.18, 900.0, 0.15)
		"siren":
			return _tone(620.0, 0.7, 0.3, 880.0)
		"switch":
			return _tone(380.0, 0.07, 0.3, 260.0, 0.2)
	return _tone(440.0, 0.08, 0.25)


func play(sfx: String, volume_db: float = 0.0) -> void:
	var stream := _sfx_stream(sfx)
	if stream == null:
		return
	for p in _players:
		if not p.playing:
			p.stream = stream
			p.volume_db = volume_db
			p.play()
			return


func _music_stream(track: String) -> AudioStream:
	if AssetLibrary != null and AssetLibrary.available:
		var hd: AudioStream = AssetLibrary.load_stream("music", track)
		if hd != null:
			return hd
	var def: Dictionary = MUSIC_DRONES.get(track, MUSIC_DRONES["planning"])
	return _drone(float(def["base"]), float(def["dur"]))


func play_music(track: String) -> void:
	if _music_playing == track:
		return
	_music_playing = track
	_music_active = (_music_active + 1) % _music_players.size()
	var stream := _music_stream(track)
	var m := _music_players[_music_active]
	m.stream = stream
	m.volume_db = -40.0
	m.play()


func stop_music() -> void:
	_music_playing = ""


func is_music_playing(track: String = "") -> bool:
	if track == "":
		return _music_playing != ""
	return _music_playing == track


func current_music() -> String:
	return _music_playing


func _ambience_stream(ambience: String) -> AudioStream:
	if AssetLibrary != null and AssetLibrary.available:
		var hd: AudioStream = AssetLibrary.load_stream("ambience", ambience)
		if hd != null:
			return hd
	return _ambience_fallback(ambience)


func play_ambience(ambience: String) -> void:
	if _ambience_name == ambience or _ambience_player == null:
		return
	_ambience_name = ambience
	var stream := _ambience_stream(ambience)
	_ambience_player.stream = stream
	_ambience_player.volume_db = -40.0
	_ambience_target_db = AMBIENCE_VOLUME_DB
	_ambience_player.play()


func stop_ambience() -> void:
	_ambience_name = ""
	_ambience_target_db = -80.0


func current_ambience() -> String:
	return _ambience_name


## Small looping procedural noise bed used when the HD pack is missing.
func _ambience_fallback(ambience: String) -> AudioStreamWAV:
	var key := "amb_%s" % ambience
	if _cache.has(key):
		return _cache[key]
	var duration := 3.0
	var count := int(SAMPLE_RATE * duration)
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(ambience) & 0x7fffffff
	var low := 0.0
	var tone := 0.0
	match ambience:
		"night_wind":
			tone = 85.0
		"rain_storm":
			tone = 140.0
		"fog_drift":
			tone = 62.0
		"prison_hum":
			tone = 120.0
		_:
			tone = 48.0
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		# One-pole low-pass noise plus a slow swell, seamless at the loop point.
		low = low * 0.965 + rng.randf_range(-1.0, 1.0) * 0.035
		var swell := 0.65 + 0.35 * sin(TAU * t / duration)
		var s := low * 3.0 * swell + sin(TAU * tone * t) * 0.08
		var v := int(clampf(s * 0.4, -1.0, 1.0) * 32767.0)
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


func _process(delta: float) -> void:
	# Crossfade the active music track in and the old one out.
	for i in _music_players.size():
		var m := _music_players[i]
		if not m.playing:
			continue
		var target := MUSIC_VOLUME_DB if (i == _music_active and _music_playing != "") else -80.0
		m.volume_db = move_toward(m.volume_db, target, FADE_SPEED_DB * delta)
		if m.volume_db <= -79.0:
			m.stop()
	if _ambience_player != null and _ambience_player.playing:
		_ambience_player.volume_db = move_toward(_ambience_player.volume_db, _ambience_target_db, FADE_SPEED_DB * delta)
		if _ambience_player.volume_db <= -79.0:
			_ambience_player.stop()
