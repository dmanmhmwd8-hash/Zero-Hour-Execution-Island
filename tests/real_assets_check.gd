extends Node
## CI check: verifies the real CC0 asset pack (Poly Haven + KayKit) is present
## and loadable in Godot. Run after tools/fetch_real_assets.py:
##   godot --headless --path . res://tests/real_assets_check.tscn
## Exit code 0 = pack OK, 1 = missing or broken.

const MIN_MODELS := 20
const MIN_TEXTURES := 8
const MIN_UI := 4
const MIN_CHARACTERS := 2
const REQUIRED_MODELS: Array[String] = [
	"crate_wood", "crate_military", "barrels_wood", "rock_cluster", "rock_boulder",
	"rock_coast", "dead_tree", "dry_tree", "shrub", "fern", "lantern", "jerrycan",
	"lifebuoy", "life_jacket", "bolt_cutters", "gate_iron", "boat", "barrier",
]
const REQUIRED_UI: Array[String] = ["menu_bg", "loading_bg", "results_bg", "fail_bg"]
const REQUIRED_TEXTURES: Array[String] = ["sand", "concrete", "rusty_metal", "wood_plank", "moss_rock", "grass", "mud"]


func _ready() -> void:
	AssetLibrary.reload()
	var ok := true
	print("REAL CHECK: available=%s summary=%s" % [str(AssetLibrary.real_available), AssetLibrary.summary()])
	if not AssetLibrary.real_available:
		print("REAL CHECK FAILED: assets/real/manifest.json missing or invalid (run tools/fetch_real_assets.py)")
		get_tree().quit(1)
		return

	# 1) Models: every listed model instantiates and has at least one mesh.
	var models := AssetLibrary.real_model_ids()
	var models_ok := 0
	var model_fail: Array[String] = []
	for id in models:
		var inst := AssetLibrary.instantiate_model(id)
		if inst == null:
			model_fail.append(id + ":load")
			continue
		var meshes := inst.find_children("*", "MeshInstance3D", true, false)
		if meshes.is_empty():
			model_fail.append(id + ":mesh")
		else:
			models_ok += 1
		inst.free()
	for req in REQUIRED_MODELS:
		if not models.has(req):
			model_fail.append(req + ":not_listed")
	var models_pass: bool = models.size() >= MIN_MODELS and model_fail.is_empty()
	print("REAL CHECK: models=%d ok=%d failed=%s" % [models.size(), models_ok, str(model_fail)])
	ok = ok and models_pass

	# 2) Characters: GLB loads, has meshes and the animations used by gameplay.
	var chars := AssetLibrary.real_character_ids()
	var char_fail: Array[String] = []
	for id in ["player", "guard"]:
		if not chars.has(id):
			char_fail.append(id + ":not_listed")
			continue
		var ch := AssetLibrary.instantiate_character(id, 1.8)
		if ch == null:
			char_fail.append(id + ":load")
			continue
		var ap = ch.get_meta("animation_player", null)
		if ap == null:
			char_fail.append(id + ":no_anim")
		else:
			for anim in ["Idle", "Walking_A", "Running_A", "Lie_Idle"]:
				if not (ap as AnimationPlayer).has_animation(anim):
					char_fail.append(id + ":" + anim)
		var meshes := ch.find_children("*", "MeshInstance3D", true, false)
		if meshes.is_empty():
			char_fail.append(id + ":mesh")
		ch.free()
	var chars_pass: bool = chars.size() >= MIN_CHARACTERS and char_fail.is_empty()
	print("REAL CHECK: characters=%d failed=%s" % [chars.size(), str(char_fail)])
	ok = ok and chars_pass

	# 3) PBR textures: albedo, normal and roughness decode for every texture.
	var tex_ids := AssetLibrary.real_texture_ids()
	var tex_fail: Array[String] = []
	for id in tex_ids:
		for map in ["albedo", "normal", "roughness"]:
			var tex: Texture2D = AssetLibrary.real_texture(id, map, 128)
			if tex == null:
				tex_fail.append(id + ":" + map)
	for req in REQUIRED_TEXTURES:
		if not tex_ids.has(req):
			tex_fail.append(req + ":not_listed")
	var tex_pass: bool = tex_ids.size() >= MIN_TEXTURES and tex_fail.is_empty()
	print("REAL CHECK: textures=%d failed=%s" % [tex_ids.size(), str(tex_fail)])
	ok = ok and tex_pass

	# 4) UI backgrounds: real panoramas decode as textures.
	var ui_ids := AssetLibrary.real_ui_ids()
	var ui_fail: Array[String] = []
	for id in ui_ids:
		var ui_tex: Texture2D = AssetLibrary.real_ui_texture(id, 512)
		if ui_tex == null:
			ui_fail.append(id)
	for req in REQUIRED_UI:
		if not ui_ids.has(req):
			ui_fail.append(req + ":not_listed")
	var ui_pass: bool = ui_ids.size() >= MIN_UI and ui_fail.is_empty()
	print("REAL CHECK: ui=%d failed=%s" % [ui_ids.size(), str(ui_fail)])
	ok = ok and ui_pass

	# 5) Integration: the real game world actually uses the models.
	var world_ok: bool = await _check_world_integration()
	ok = ok and world_ok

	if ok:
		print("REAL CHECK PASSED")
		get_tree().quit(0)
	else:
		print("REAL CHECK FAILED: real asset pack is incomplete")
		get_tree().quit(1)


func _check_world_integration() -> bool:
	NetworkManager.start_solo()
	var scene: PackedScene = load("res://scenes/game/game_world.tscn")
	var world = scene.instantiate()
	add_child(world)
	await get_tree().process_frame
	await get_tree().physics_frame
	var usage: Dictionary = world.model_usage()
	var total := 0
	for k in usage:
		total += int(usage[k])
	var chars_real := true
	for g in world.guards:
		if g.body_mesh == null or String(g.body_mesh.name) != "RealCharacter_guard":
			chars_real = false
	for pid in world.players:
		var p = world.players[pid]
		if p.body_mesh == null or String(p.body_mesh.name) != "RealCharacter_player":
			chars_real = false
	var pass_ok: bool = usage.size() >= 18 and total >= 40 and chars_real
	print("REAL CHECK: world models=%d instances=%d characters_real=%s usage=%s" % [usage.size(), total, str(chars_real), str(usage)])
	world.queue_free()
	await get_tree().process_frame
	NetworkManager.leave_game(false)
	return pass_ok
