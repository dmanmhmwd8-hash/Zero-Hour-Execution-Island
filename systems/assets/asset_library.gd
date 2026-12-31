extends Node
## AssetLibrary: autoload that exposes the optional HD asset pack.
## HD assets (4K PBR textures, 8K sky panorama, cinematic music, ambience)
## are generated in CI and placed in res://assets/hd/. They are not stored
## in git. When the pack is missing, the game uses its procedural fallback
## and every accessor returns null / an empty list.

const HD_ROOT: String = "res://assets/hd"
const MANIFEST_PATH: String = "res://assets/hd/manifest.json"

var available: bool = false
var manifest: Dictionary = {}
var _textures: Dictionary = {}
var _streams: Dictionary = {}


func _ready() -> void:
	reload()


func reload() -> void:
	available = false
	manifest = {}
	_textures.clear()
	_streams.clear()
	if not FileAccess.file_exists(MANIFEST_PATH):
		return
	var f := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if f == null:
		return
	var raw := f.get_as_text()
	f.close()
	parse_manifest(raw)


## Parse a manifest JSON string. Returns true when the pack is usable.
func parse_manifest(raw: String) -> bool:
	available = false
	manifest = {}
	var parsed = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	return apply_manifest(parsed as Dictionary)


## Install an already parsed manifest (used by tests and by parse_manifest).
func apply_manifest(data: Dictionary) -> bool:
	manifest = data
	var mats = data.get("materials", {})
	var audio = data.get("audio", {})
	var has_mat := typeof(mats) == TYPE_DICTIONARY and not (mats as Dictionary).is_empty()
	var has_audio := typeof(audio) == TYPE_DICTIONARY and not (audio as Dictionary).is_empty()
	available = has_mat or has_audio
	return available


func version() -> String:
	return String(manifest.get("version", ""))


func material_ids() -> Array[String]:
	var out: Array[String] = []
	var mats = manifest.get("materials", {})
	if typeof(mats) == TYPE_DICTIONARY:
		var keys: Array = (mats as Dictionary).keys()
		keys.sort()
		for k in keys:
			out.append(String(k))
	return out


func has_material(id: String) -> bool:
	return material_ids().has(id)


func audio_ids(category: String) -> Array[String]:
	var out: Array[String] = []
	var audio = manifest.get("audio", {})
	if typeof(audio) != TYPE_DICTIONARY:
		return out
	var group = (audio as Dictionary).get(category, {})
	if typeof(group) == TYPE_DICTIONARY:
		var keys: Array = (group as Dictionary).keys()
		keys.sort()
		for k in keys:
			out.append(String(k))
	return out


## Resolve a relative manifest path (for example "textures/concrete_albedo.pngraw")
## into a res:// path. Returns "" when the file is not present.
func resolve(rel_path: String) -> String:
	if rel_path == "":
		return ""
	var full := HD_ROOT + "/" + rel_path
	if FileAccess.file_exists(full):
		return full
	return ""


func texture_file(id: String, kind: String = "albedo") -> String:
	var mats = manifest.get("materials", {})
	if typeof(mats) != TYPE_DICTIONARY:
		return ""
	var entry = (mats as Dictionary).get(id, {})
	if typeof(entry) != TYPE_DICTIONARY:
		return ""
	return resolve(String((entry as Dictionary).get(kind, "")))


func sky_file(id: String = "night") -> String:
	var sky = manifest.get("sky", {})
	if typeof(sky) != TYPE_DICTIONARY:
		return ""
	var entry = (sky as Dictionary).get(id, {})
	if typeof(entry) != TYPE_DICTIONARY:
		return ""
	return resolve(String((entry as Dictionary).get("file", "")))


func audio_file(category: String, id: String) -> String:
	var audio = manifest.get("audio", {})
	if typeof(audio) != TYPE_DICTIONARY:
		return ""
	var group = (audio as Dictionary).get(category, {})
	if typeof(group) != TYPE_DICTIONARY:
		return ""
	var entry = (group as Dictionary).get(id, {})
	if typeof(entry) != TYPE_DICTIONARY:
		return ""
	return resolve(String((entry as Dictionary).get("file", "")))


## Load a raw image (.pngraw) from the HD pack and downscale it to max_size for mobile GPUs.
func load_texture(id: String, kind: String = "albedo", max_size: int = 1024) -> Texture2D:
	var path := texture_file(id, kind)
	if path == "":
		return null
	var key := "%s|%s|%d" % [path, kind, max_size]
	if _textures.has(key):
		return _textures[key] as Texture2D
	var tex := _read_texture(path, max_size)
	if tex != null:
		_textures[key] = tex
	return tex


func sky_texture(id: String = "night", max_size: int = 2048) -> Texture2D:
	var path := sky_file(id)
	if path == "":
		return null
	var key := "sky|%s|%d" % [path, max_size]
	if _textures.has(key):
		return _textures[key] as Texture2D
	var tex := _read_texture(path, max_size)
	if tex != null:
		_textures[key] = tex
	return tex


func _read_texture(path: String, max_size: int) -> Texture2D:
	var img := Image.new()
	var err := ERR_CANT_OPEN
	# Files use the ".pngraw" extension so the importer skips them; decode the
	# PNG bytes directly from the pack instead of relying on the extension.
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() > 0:
		err = img.load_png_from_buffer(bytes)
	if err != OK:
		err = img.load(path)
	if err != OK:
		return null
	if max_size > 0 and (img.get_width() > max_size or img.get_height() > max_size):
		var w := img.get_width()
		var h := img.get_height()
		var factor := float(max_size) / float(maxi(w, h))
		img.resize(maxi(1, int(float(w) * factor)), maxi(1, int(float(h) * factor)), Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)


## Load a music or ambience stream. Supports OGG Vorbis and WAV files.
func load_stream(category: String, id: String) -> AudioStream:
	var path := audio_file(category, id)
	if path == "":
		return null
	return load_stream_from_path(path)


func load_stream_from_path(path: String) -> AudioStream:
	if path == "":
		return null
	if _streams.has(path):
		return _streams[path] as AudioStream
	if not ResourceLoader.exists(path):
		return null
	var res = load(path)
	if not (res is AudioStream):
		return null
	var stream := res as AudioStream
	# HD audio is imported by Godot, so it is loaded as a normal resource.
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamWAV:
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
		(stream as AudioStreamWAV).loop_end = maxi(1, int((stream as AudioStreamWAV).get_length() * float((stream as AudioStreamWAV).mix_rate)))
	_streams[path] = stream
	return stream


func summary() -> String:
	if not available:
		return "الوضع الأساسي: رسومات وصوت إجرائي"
	return "حزمة HD v%s: %d خامة، %d مقطع موسيقى، %d صوت بيئة" % [
		version(), material_ids().size(), audio_ids("music").size(), audio_ids("ambience").size()
	]
