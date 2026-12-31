extends Node
## CI check: verifies the generated HD asset pack is present and loadable.
## Run after tools/generate_hd_assets.py:
##   godot --headless --path . res://tests/hd_assets_check.tscn
## Exit code 0 = pack OK, 1 = missing or broken.

func _ready() -> void:
	AssetLibrary.reload()
	print("HD CHECK: available=%s summary=%s" % [str(AssetLibrary.available), AssetLibrary.summary()])
	if not AssetLibrary.available:
		print("HD CHECK FAILED: manifest missing or invalid")
		get_tree().quit(1)
		return
	var mats := AssetLibrary.material_ids()
	var music := AssetLibrary.audio_ids("music")
	var ambience := AssetLibrary.audio_ids("ambience")
	var tex: Texture2D = AssetLibrary.load_texture(mats[0], "albedo", 512) if mats.size() > 0 else null
	var nrm: Texture2D = AssetLibrary.load_texture(mats[0], "normal", 512) if mats.size() > 0 else null
	var sky: Texture2D = AssetLibrary.sky_texture("night", 512)
	var stream: AudioStream = AssetLibrary.load_stream("music", music[0]) if music.size() > 0 else null
	var amb_stream: AudioStream = AssetLibrary.load_stream("ambience", ambience[0]) if ambience.size() > 0 else null
	print("HD CHECK: materials=%d music=%d ambience=%d albedo=%s normal=%s sky=%s music_stream=%s ambient_stream=%s" % [
		mats.size(), music.size(), ambience.size(), str(tex != null), str(nrm != null),
		str(sky != null), str(stream != null), str(amb_stream != null),
	])
	var ok: bool = mats.size() >= 4 and music.size() >= 6 and ambience.size() >= 4 \
		and tex != null and nrm != null and sky != null and stream != null and amb_stream != null
	if ok:
		print("HD CHECK PASSED")
		get_tree().quit(0)
	else:
		print("HD CHECK FAILED: asset pack is incomplete")
		get_tree().quit(1)
