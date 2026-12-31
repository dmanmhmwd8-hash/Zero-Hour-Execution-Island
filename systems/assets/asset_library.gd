extends Node
## AssetLibrary: autoload that exposes the optional HD asset pack and the
## real CC0 asset pack (models, PBR textures, UI backgrounds, characters).
##
## HD assets (4K PBR textures, 8K sky panorama, cinematic music, ambience)
## are generated in CI into res://assets/hd/. Real assets (Poly Haven and
## KayKit, all CC0) are downloaded in CI by tools/fetch_real_assets.py into
## res://assets/real/. Nothing binary is stored in git. When a pack is
## missing, every accessor returns null / an empty list and the game uses
## its procedural fallback.

const HD_ROOT: String = "res://assets/hd"
const MANIFEST_PATH: String = "res://assets/hd/manifest.json"
const REAL_ROOT: String = "res://assets/real"
const REAL_MANIFEST_PATH: String = "res://assets/real/manifest.json"

var available: bool = false
var manifest: Dictionary = {}
var _textures: Dictionary = {}
var _streams: Dictionary = {}

var real_available: bool = false
var real_manifest: Dictionary = {}
var _real_textures: Dictionary = {}
var _real_scenes: Dictionary = {}


func _ready() -> void:
	reload()


func reload() -> void:
	available = false
	manifest = {}
	_textures.clear()
	_streams.clear()
	if not FileAccess.file_exists(MANIFEST_PATH):
		_reload_real()
		return
	var f := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if f == null:
		_reload_real()
		return
	var raw := f.get_as_text()
	f.close()
	parse_manifest(raw)
	_reload_real()


func _reload_real() -> void:
	real_available = false
	real_manifest = {}
	_real_textures.clear()
	_real_scenes.clear()
	if not FileAccess.file_exists(REAL_MANIFEST_PATH):
		return
	var f := FileAccess.open(REAL_MANIFEST_PATH, FileAccess.READ)
	if f == null:
		return
	var raw := f.get_as_text()
	f.close()
	parse_real_manifest(raw)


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
		var keys: Array = group.keys()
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
	var hd_text := "الوضع الأساسي: رسومات وصوت إجرائي"
	if available:
		hd_text = "حزمة HD v%s: %d خامة، %d مقطع موسيقى، %d صوت بيئة" % [
			version(), material_ids().size(), audio_ids("music").size(), audio_ids("ambience").size()
		]
	if real_available:
		hd_text += " + أصول حقيقية CC0: %d مجسماً، %d خامة، %d خلفية، %d شخصية" % [
			real_model_ids().size(), real_texture_ids().size(), real_ui_ids().size(), real_character_ids().size()
		]
	return hd_text


# ===========================================================================
# Real CC0 asset pack (downloaded in CI by tools/fetch_real_assets.py)
# ===========================================================================

func parse_real_manifest(raw: String) -> bool:
	real_available = false
	real_manifest = {}
	var parsed = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	return apply_real_manifest(parsed as Dictionary)


func apply_real_manifest(data: Dictionary) -> bool:
	real_manifest = data
	var has_any := false
	for key in ["models", "characters", "textures", "ui"]:
		var group = data.get(key, {})
		if typeof(group) == TYPE_DICTIONARY and not (group as Dictionary).is_empty():
			has_any = true
	real_available = has_any
	return real_available


func real_group_ids(group: String) -> Array[String]:
	var out: Array[String] = []
	var data = real_manifest.get(group, {})
	if typeof(data) == TYPE_DICTIONARY:
		var keys: Array = (data as Dictionary).keys()
		keys.sort()
		for k in keys:
			out.append(String(k))
	return out


func real_model_ids() -> Array[String]:
	return real_group_ids("models")


func real_character_ids() -> Array[String]:
	return real_group_ids("characters")


func real_texture_ids() -> Array[String]:
	return real_group_ids("textures")


func real_ui_ids() -> Array[String]:
	return real_group_ids("ui")


func real_has(group: String, id: String) -> bool:
	return real_group_ids(group).has(id)


## Resolve a path relative to assets/real/ for raw files (jpgraw/pngraw) that
## are shipped through export_presets include_filter.
func real_resolve(rel_path: String) -> String:
	if rel_path == "":
		return ""
	var full := REAL_ROOT + "/" + rel_path
	if FileAccess.file_exists(full):
		return full
	return ""


func real_texture_path(id: String, map: String = "albedo") -> String:
	var data = real_manifest.get("textures", {})
	if typeof(data) != TYPE_DICTIONARY:
		return ""
	var entry = (data as Dictionary).get(id, {})
	if typeof(entry) != TYPE_DICTIONARY:
		return ""
	return real_resolve(String((entry as Dictionary).get(map, "")))


func real_ui_path(id: String) -> String:
	var data = real_manifest.get("ui", {})
	if typeof(data) != TYPE_DICTIONARY:
		return ""
	var entry = (data as Dictionary).get(id, {})
	if typeof(entry) != TYPE_DICTIONARY:
		return ""
	return real_resolve(String((entry as Dictionary).get("file", "")))


func _real_scene_rel(id: String) -> String:
	for group in ["models", "characters"]:
		var data = real_manifest.get(group, {})
		if typeof(data) != TYPE_DICTIONARY:
			continue
		var entry = (data as Dictionary).get(id, {})
		if typeof(entry) == TYPE_DICTIONARY:
			var rel := String((entry as Dictionary).get("file", ""))
			if rel != "":
				return rel
	return ""


func real_model_path(id: String) -> String:
	var rel := _real_scene_rel(id)
	if rel == "":
		return ""
	var full := REAL_ROOT + "/" + rel
	if ResourceLoader.exists(full):
		return full
	return ""


## Load a real PBR texture map ("albedo", "normal", "roughness"). Files are
## ".jpgraw" so the importer keeps them raw and the APK stays unmodified.
func real_texture(id: String, map: String = "albedo", max_size: int = 1024) -> Texture2D:
	var path := real_texture_path(id, map)
	if path == "":
		return null
	var key := "real|%s|%s|%d" % [path, map, max_size]
	if _real_textures.has(key):
		return _real_textures[key] as Texture2D
	var tex := _read_real_image(path, max_size)
	if tex != null:
		_real_textures[key] = tex
	return tex


## Load a real photo background for menus and results ("menu_bg", ...).
func real_ui_texture(id: String, max_size: int = 0) -> Texture2D:
	var path := real_ui_path(id)
	if path == "":
		return null
	var key := "real|ui|%s|%d" % [path, max_size]
	if _real_textures.has(key):
		return _real_textures[key] as Texture2D
	var tex := _read_real_image(path, max_size)
	if tex != null:
		_real_textures[key] = tex
	return tex


func _read_real_image(path: String, max_size: int) -> Texture2D:
	var img := Image.new()
	var err := ERR_CANT_OPEN
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() > 0:
		if path.ends_with(".pngraw"):
			err = img.load_png_from_buffer(bytes)
		else:
			err = img.load_jpg_from_buffer(bytes)
		if err != OK:
			err = img.load_png_from_buffer(bytes)
	if err != OK:
		err = img.load(path)
	if err != OK:
		return null
	if max_size > 0 and (img.get_width() > max_size or img.get_height() > max_size):
		var factor := float(max_size) / float(maxi(img.get_width(), img.get_height()))
		img.resize(maxi(1, int(float(img.get_width()) * factor)), maxi(1, int(float(img.get_height()) * factor)), Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)


func _real_scene(id: String) -> PackedScene:
	if _real_scenes.has(id):
		return _real_scenes[id] as PackedScene
	var path := real_model_path(id)
	if path == "":
		return null
	var res = load(path)
	if not (res is PackedScene):
		return null
	_real_scenes[id] = res
	return res as PackedScene


## Instantiate a real GLTF/GLB model by its logical id ("crate_wood", ...).
## Returns null when the real asset pack is absent so callers can fall back.
func instantiate_model(id: String) -> Node3D:
	var scene := _real_scene(id)
	if scene == null:
		return null
	var node := scene.instantiate()
	if not (node is Node3D):
		node.queue_free()
		return null
	var n3 := node as Node3D
	n3.name = "Real_" + id
	return n3


## Instantiate a real character (GLB with skeleton + 76 animations), scaled
## so it stands target_height metres tall with its feet at y = 0. Returns a
## wrapper Node3D whose meta "animation_player" points at its AnimationPlayer.
func instantiate_character(id: String, target_height: float = 1.8, tint: Color = Color.WHITE) -> Node3D:
	var scene := _real_scene(id)
	if scene == null:
		return null
	var inst := scene.instantiate()
	if not (inst is Node3D):
		inst.queue_free()
		return null
	var model := inst as Node3D
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	var aabb := AABB()
	var first := true
	for m in meshes:
		var mi := m as MeshInstance3D
		if mi.mesh == null:
			continue
		var a := mi.get_aabb()
		if first:
			aabb = a
			first = false
		else:
			aabb = aabb.merge(a)
	if first or aabb.size.y <= 0.01:
		model.queue_free()
		return null
	var factor := target_height / aabb.size.y
	model.scale = Vector3.ONE * factor
	model.position = Vector3(0, -aabb.position.y * factor, 0)
	if tint != Color.WHITE:
		_apply_tint(meshes, tint)
	var wrapper := Node3D.new()
	wrapper.name = "RealCharacter_" + id
	wrapper.add_child(model)
	var ap := model.find_child("AnimationPlayer", true, false)
	if ap != null:
		wrapper.set_meta("animation_player", ap)
	wrapper.set_meta("model", model)
	wrapper.set_meta("height", target_height)
	return wrapper


func _apply_tint(meshes: Array, tint: Color) -> void:
	for m in meshes:
		var mi := m as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var mat = mi.mesh.surface_get_material(i)
			if mat is StandardMaterial3D:
				var dup := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				var base: Color = dup.albedo_color
				dup.albedo_color = Color(base.r * tint.r, base.g * tint.g, base.b * tint.b, base.a)
				mi.set_surface_override_material(i, dup)
