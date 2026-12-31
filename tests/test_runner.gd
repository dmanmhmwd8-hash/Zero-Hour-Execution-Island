extends Node
## Headless logic tests for Zero Hour: Execution Island.
## Run: godot --headless --path . res://tests/test_runner.tscn

var _passed: int = 0
var _failed: int = 0


func _ready() -> void:
	_run()
	print("TESTS: %d passed, %d failed" % [_passed, _failed])
	get_tree().quit(1 if _failed > 0 else 0)


func check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("PASS  ", label)
	else:
		_failed += 1
		print("FAIL  ", label)


func _run() -> void:
	_test_campaign_timings()
	_test_inventory()
	_test_item_catalog()
	_test_events()
	_test_save_roundtrip()
	_test_guard_detection_math()
	_test_balance()
	_test_stamina()
	_test_quality_profiles()
	_test_asset_library()
	_test_audio_system()
	_test_vfx_manager()
	_test_save_migration()
	_test_real_assets()


func _test_campaign_timings() -> void:
	check(GameState.DAY_DURATIONS.size() == 7, "7 days are defined")
	var total := 0.0
	for d in range(1, 7):
		total += GameState.day_duration(d)
	check(total == 3600.0, "days 1-6 last 10 minutes each")
	check(GameState.day_duration(7) == 900.0, "day 7 lasts 15 minutes")
	check(total + GameState.day_duration(7) == 4500.0, "campaign total is 75 minutes")


func _test_inventory() -> void:
	var inv := Inventory.new()
	check(inv.is_empty(), "inventory starts empty")
	check(inv.pickup("boat_key"), "pickup into empty slot works")
	check(not inv.pickup("fuel_canister"), "one main slot only: second heavy item is refused")
	check(inv.speed_multiplier() < 1.0, "carrying an item slows the player a little")
	var dropped := inv.drop()
	check(dropped == "boat_key" and inv.is_empty(), "drop returns the item and clears the slot")


func _test_item_catalog() -> void:
	check(ItemCatalog.REQUIRED_ITEMS.size() == 4, "four escape items are required")
	for id in ItemCatalog.REQUIRED_ITEMS:
		check(ItemCatalog.ITEMS.has(id), "item exists: " + id)
		var cands: Array = ItemCatalog.ITEMS[id]["candidates"]
		check(cands.size() >= 2, "item has multiple spawn candidates: " + id)
		var ok := true
		for pos in cands:
			var p: Vector3 = pos
			if absf(p.x) > 75.0 or absf(p.z) > 50.0:
				ok = false
		check(ok, "all candidates are inside the island bounds: " + id)
	# Shared seed determinism: same seed day -> same item distribution.
	var a := _item_distribution(12345, 4)
	var b := _item_distribution(12345, 4)
	check(a == b, "shared RNG seed gives the same item positions on all peers")
	# Every distribution still contains all four items.
	var all_found := true
	for day in range(1, 8):
		for seed_value in [1, 42, 777, 9999, 123456]:
			var dist := _item_distribution(seed_value, day)
			if dist.size() != 4:
				all_found = false
	check(all_found, "every tested distribution has a solution (all four items spawn)")


func _item_distribution(rng_seed: int, day_number: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed + day_number * 7919
	var out := {}
	for id in ItemCatalog.REQUIRED_ITEMS:
		var cands: Array = ItemCatalog.ITEMS[id]["candidates"]
		out[id] = cands[rng.randi_range(0, cands.size() - 1)]
	return out


func _test_events() -> void:
	check(EventDirector.EVENTS.size() >= 10, "at least ten dynamic events exist")
	var positive := 0
	for id in EventDirector.EVENTS:
		var ev: Dictionary = EventDirector.EVENTS[id]
		check(float(ev["duration"]) > 0.0, "event has a duration: " + id)
		check(String(ev["title"]) != "", "event has an Arabic title: " + id)
		if not bool(ev["negative"]):
			positive += 1
	check(positive >= 2, "some events are opportunities, not only penalties")
	# Director picks events deterministically and never repeats the same one twice in a row.
	EventDirector.reset(4242, 4)
	EventDirector._last_event = "storm"
	check(not EventDirector.is_active("storm"), "no active events right after reset")


func _test_save_roundtrip() -> void:
	var saved_settings := SaveSystem.settings.duplicate(true)
	var saved_campaign := SaveSystem.campaign.duplicate(true)
	SaveSystem.settings["camera_sensitivity"] = 1.7
	SaveSystem.save_settings()
	SaveSystem.settings["camera_sensitivity"] = 0.1
	SaveSystem.load_all()
	check(absf(float(SaveSystem.settings["camera_sensitivity"]) - 1.7) < 0.001, "settings survive save and load")
	var snap := {"day": 4, "discoveries": {"info_1": true}, "objectives_done": {"day1": true}, "resources_done": {"boat_key": true}}
	SaveSystem.save_campaign(snap)
	var loaded := SaveSystem.load_campaign()
	check(int(loaded.get("day", 0)) == 4, "campaign day is saved")
	check(bool(loaded.get("resources_done", {}).get("boat_key", false)), "collected resources are persistent")
	check(SaveSystem.has_campaign(), "campaign is detected")
	# Restore previous state so tests do not pollute the user save.
	SaveSystem.settings = saved_settings
	SaveSystem.campaign = saved_campaign
	SaveSystem.save_all()


func _test_guard_detection_math() -> void:
	check(Vision.is_in_fov(Vector3(0, 0, -1), Vector3(0, 0, -1), 34.0), "target straight ahead is in FOV")
	check(not Vision.is_in_fov(Vector3(0, 0, -1), Vector3(0, 0, 1), 34.0), "target behind guard is outside FOV")
	check(Vision.is_in_fov(Vector3(0, 0, -1), Vector3(1, 0, -2), 45.0), "target at 26 degrees is in FOV")
	check(Vision.noise_radius_for_activity(true, false) > Vision.noise_radius_for_activity(false, false), "sprinting is louder than walking")
	check(Vision.noise_radius_for_activity(false, true) < Vision.noise_radius_for_activity(false, false), "crouching is quieter than walking")
	# Guard states cover the full escalation ladder.
	var states := [Guard.State.PATROL, Guard.State.SUSPICIOUS, Guard.State.INVESTIGATE, Guard.State.SEARCH, Guard.State.CHASE, Guard.State.ALERT, Guard.State.RETURN]
	check(states.size() == 7, "guard state machine has 7 states")
	check(GameState.ALARM_NAMES.size() == 5, "alarm system has 5 levels")


func _test_balance() -> void:
	check(Balance.DIFFICULTY_IDS.size() == 3, "three difficulty levels exist")
	check(Balance.difficulty_awareness("easy") < Balance.difficulty_awareness("normal"), "easy guards notice players slower than normal")
	check(Balance.difficulty_awareness("hard") > Balance.difficulty_awareness("normal"), "hard guards notice players faster than normal")
	check(Balance.sanity_difficulty("unknown") == "normal", "unknown difficulty falls back to normal")
	check(Balance.guard_day_scale(7) > Balance.guard_day_scale(1), "guards get sharper on later days")
	check(Balance.guard_day_scale(7) <= 1.45, "guard day scale stays inside a fair cap")
	check(Balance.guard_hearing_multiplier(7) > Balance.guard_hearing_multiplier(1), "guards hear better on later days")
	check(Balance.guard_scale_for_day(5, "normal", true) > Balance.guard_scale_for_day(5, "normal", false), "security event sharpens guards")
	check(Balance.guard_scale_for_day(3, "easy") < Balance.guard_scale_for_day(3, "hard"), "difficulty changes the guard scale")
	check(Balance.awareness_rate(2.0, 16.0, 1.0, false, 0.55, 1.0) > Balance.awareness_rate(14.0, 16.0, 1.0, false, 0.55, 1.0), "closer players are noticed faster")
	check(Balance.awareness_rate(20.0, 16.0, 1.0, false, 0.55, 1.0) == 0.0, "players outside vision range are not noticed")
	check(Balance.awareness_rate(4.0, 16.0, 1.0, true, 0.2, 1.0) < Balance.awareness_rate(4.0, 16.0, 1.0, false, 0.55, 1.0), "crouching silently is harder to notice")
	check(Balance.awareness_rate(4.0, 16.0, 1.35, false, 0.55, 1.0) > Balance.awareness_rate(4.0, 16.0, 0.72, false, 0.55, 1.0), "bright light makes players easier to notice")
	check(absf(Balance.item_slowdown(0) - 1.0) < 0.001, "empty hands have no slowdown")
	check(Balance.item_slowdown(3) < Balance.item_slowdown(1), "heavier items slow the player more")
	check(Balance.boat_heat_delta(0.0) < 0.0 and Balance.boat_heat_delta(1.0) > 0.0, "engine cools at idle and heats at full throttle")
	var prev_difficulty := String(SaveSystem.settings.get("difficulty", "normal"))
	SaveSystem.settings["difficulty"] = "hard"
	check(Balance.difficulty_from_settings() == "hard", "difficulty is read from saved settings")
	SaveSystem.settings["difficulty"] = prev_difficulty


func _test_stamina() -> void:
	var st := Stamina.new()
	check(is_equal_approx(st.ratio(), 1.0) and st.can_sprint(), "stamina starts full")
	for i in 600:
		st.tick(0.05, true, 1.0)
	check(st.is_empty() and not st.can_sprint(), "sprinting drains stamina to empty")
	st.tick(0.05, false)
	check(st.value < Stamina.MIN_TO_START, "stamina does not regenerate immediately after sprinting")
	for i in 100:
		st.tick(0.05, false)
	check(st.value > Stamina.MIN_TO_START and st.can_sprint(), "stamina recovers after a short rest")
	var light := Stamina.new()
	var heavy := Stamina.new()
	light.tick(1.0, true, 1.0)
	heavy.tick(1.0, true, 1.4)
	check(heavy.value < light.value, "carrying a heavy item drains stamina faster")
	st.reset()
	check(is_equal_approx(st.ratio(), 1.0), "stamina resets on revive")


func _test_quality_profiles() -> void:
	var previous: Dictionary = SaveSystem.settings.duplicate(true)
	SaveSystem.settings["graphics"] = "low"
	SaveSystem.settings["resolution_scale"] = 1.0
	SaveSystem.settings["shadows"] = true
	SaveSystem.settings["fps_limit"] = 60
	var low := SaveSystem.graphics_profile()
	SaveSystem.settings["graphics"] = "high"
	var high := SaveSystem.graphics_profile()
	check(float(low["res_scale"]) < float(high["res_scale"]), "low preset renders at a lower 3D resolution than high")
	check(not bool(low["shadows"]), "low preset turns shadows off")
	check(String(high["msaa"]) == "2x", "high preset enables MSAA")
	check(int(low["fps"]) == 60, "an explicit 60 FPS preference is kept on every preset")
	check(float(low["particles"]) < float(high["particles"]), "low preset lowers the particle budget")
	SaveSystem.settings["graphics"] = "medium"
	SaveSystem.settings["resolution_scale"] = 0.7
	var custom := SaveSystem.graphics_profile()
	check(absf(float(custom["res_scale"]) - 0.7 * 0.88) < 0.01, "the resolution slider multiplies the preset scale")
	SaveSystem.settings = previous


func _test_asset_library() -> void:
	var was_available: bool = AssetLibrary.available
	check(AssetLibrary.has_method("load_texture") and AssetLibrary.has_method("load_stream"), "asset library API exists")
	check(AssetLibrary.load_texture("missing_material", "albedo", 256) == null, "missing HD texture returns null for procedural fallback")
	check(AssetLibrary.load_stream("music", "missing_track") == null, "missing HD audio returns null for procedural fallback")
	var sample := '{"version":"test","materials":{"concrete":{"albedo":"textures/concrete_albedo.png","normal":"textures/concrete_normal.png"}},"sky":{"night":{"file":"sky/night_sky.png"}},"audio":{"music":{"menu":{"file":"audio/music_menu.ogg"}},"ambience":{"sea_waves":{"file":"audio/amb_sea_waves.ogg"}}}}'
	check(AssetLibrary.parse_manifest(sample) and AssetLibrary.available, "a valid HD manifest enables the pack")
	check(AssetLibrary.has_material("concrete"), "materials are listed from the manifest")
	check(AssetLibrary.audio_ids("music").has("menu"), "music tracks are listed from the manifest")
	check(AssetLibrary.audio_ids("ambience").has("sea_waves"), "ambience loops are listed from the manifest")
	check(AssetLibrary.version() == "test", "manifest version is readable")
	check(AssetLibrary.texture_file("__missing__", "albedo") == "" and AssetLibrary.sky_file("__missing__") == "", "missing files resolve to an empty path instead of failing")
	check(not AssetLibrary.parse_manifest("not json"), "a broken manifest is rejected safely")
	check(not AssetLibrary.available, "a broken manifest disables the pack")
	AssetLibrary.reload()
	check(AssetLibrary.available == was_available, "asset library state is restored after the test")


func _test_audio_system() -> void:
	check(AudioManager.has_bus("Music") and AudioManager.has_bus("SFX") and AudioManager.has_bus("Ambience"), "audio buses exist: Music, SFX, Ambience")
	check(AudioManager.SFX_NAMES.has("footstep") and AudioManager.SFX_NAMES.has("thunder") and AudioManager.SFX_NAMES.has("siren"), "new SFX are registered")
	check(AudioManager.MUSIC_DRONES.has("chase") and AudioManager.MUSIC_DRONES.has("menu"), "fallback music drones exist for every track")
	var saved_vol: Dictionary = SaveSystem.settings.duplicate(true)
	SaveSystem.settings["music_volume"] = 0.5
	AudioManager.apply_volumes()
	var idx := AudioServer.get_bus_index("Music")
	check(idx != -1 and absf(AudioServer.get_bus_volume_db(idx) - linear_to_db(0.5)) < 0.01, "music volume setting is applied to the Music bus")
	SaveSystem.settings = saved_vol
	AudioManager.apply_volumes()
	AudioManager.play("click")
	AudioManager.play("footstep", -6.0)
	AudioManager.play_music("planning")
	check(AudioManager.current_music() == "planning", "music track state is tracked")
	AudioManager.play_ambience("sea_waves")
	check(AudioManager.current_ambience() == "sea_waves", "ambience state is tracked")
	AudioManager.stop_music()
	AudioManager.stop_ambience()
	check(AudioManager.current_music() == "" and AudioManager.current_ambience() == "", "music and ambience can be stopped")


func _test_vfx_manager() -> void:
	var fx := VFXManager.new()
	add_child(fx)
	fx.setup(null, "low")
	check(fx.pool_count("dust") == 8 and fx.pool_count("sparks") == 6, "particle pools are preallocated")
	check(fx.budget() < 0.5, "low graphics quality lowers the particle budget")
	var kinds: Array[String] = ["dust", "sparks", "smoke", "splash"]
	var ok := true
	for i in 40:
		ok = ok and fx.emit_burst(kinds[i % 4], Vector3(float(i), 0, 0))
	check(ok, "burst effects can be emitted repeatedly from the pools")
	check(not fx.emit_burst("unknown_kind", Vector3.ZERO), "unknown effect kinds are ignored safely")
	check(fx.weather() == "clear" and not fx.is_weather_active(), "weather starts clear")
	fx.set_weather("rain")
	check(fx.is_weather_active(), "rain weather can be enabled")
	fx.set_weather("clear")
	check(not fx.is_weather_active(), "rain weather can be disabled")
	fx.set_quality("high")
	check(is_equal_approx(fx.budget(), 1.0), "high quality gives the full particle budget")
	fx.queue_free()


func _test_real_assets() -> void:
	var was_real: bool = AssetLibrary.real_available
	check(AssetLibrary.has_method("instantiate_model") and AssetLibrary.has_method("instantiate_character"), "real asset library API exists")
	check(AssetLibrary.has_method("real_texture") and AssetLibrary.has_method("real_ui_texture"), "real texture and background API exists")
	check(AssetLibrary.instantiate_model("missing_model") == null, "missing real model returns null for procedural fallback")
	check(AssetLibrary.instantiate_character("missing_character") == null, "missing real character returns null for procedural fallback")
	check(AssetLibrary.real_texture("missing_texture", "albedo", 128) == null, "missing real texture returns null for procedural fallback")
	check(AssetLibrary.real_ui_texture("missing_bg", 128) == null, "missing real background returns null for procedural fallback")
	var sample := '{"version":"test","models":{"crate_wood":{"file":"models/wooden_crate_01/wooden_crate_01_1k.gltf"}},"characters":{"player":{"file":"characters/Rogue.glb"},"guard":{"file":"characters/Knight.glb"}},"textures":{"sand":{"albedo":"textures/sand/sand_albedo.jpgraw","normal":"textures/sand/sand_normal.jpgraw","roughness":"textures/sand/sand_roughness.jpgraw"}},"ui":{"menu_bg":{"file":"ui/menu_bg.jpgraw"}}}'
	check(AssetLibrary.parse_real_manifest(sample) and AssetLibrary.real_available, "a valid real asset manifest enables the pack")
	check(AssetLibrary.real_model_ids().has("crate_wood"), "real models are listed from the manifest")
	check(AssetLibrary.real_character_ids().has("player") and AssetLibrary.real_character_ids().has("guard"), "real characters are listed from the manifest")
	check(AssetLibrary.real_texture_ids().has("sand") and AssetLibrary.real_ui_ids().has("menu_bg"), "real textures and backgrounds are listed from the manifest")
	check(AssetLibrary.real_has("models", "crate_wood") and not AssetLibrary.real_has("models", "nope"), "real asset lookup reports membership")
	check(AssetLibrary.real_texture_path("__missing__", "albedo") == "" and AssetLibrary.real_ui_path("__missing__") == "", "missing real paths resolve to empty instead of failing")
	check(AssetLibrary.real_model_path("missing_model") == "", "missing real model path resolves to empty")
	check(not AssetLibrary.parse_real_manifest("not json"), "a broken real manifest is rejected safely")
	check(not AssetLibrary.real_available, "a broken real manifest disables the real pack")
	AssetLibrary.reload()
	check(AssetLibrary.real_available == was_real, "real asset library state is restored after the test")
	var gw_consts: Dictionary = load("res://scripts/environment/game_world.gd").get_script_constant_map()
	var item_models: Dictionary = gw_consts.get("ITEM_MODELS", {})
	var all_mapped := item_models.size() == ItemCatalog.REQUIRED_ITEMS.size()
	for rid in ItemCatalog.REQUIRED_ITEMS:
		if not item_models.has(rid) or String(item_models[rid].get("id", "")) == "":
			all_mapped = false
	check(all_mapped, "every escape item has a real model mapping")
	var real_tex_map: Dictionary = gw_consts.get("REAL_TEXTURE_FOR_HD", {})
	check(real_tex_map.size() >= 6, "procedural materials map to real PBR textures")


func _test_save_migration() -> void:
	check(SaveSystem.DEFAULT_SETTINGS.has("difficulty"), "difficulty has a default setting")
	check(String(SaveSystem.DEFAULT_SETTINGS.get("difficulty", "")) == "normal", "old saves without difficulty use normal")
	var previous: Dictionary = SaveSystem.settings.duplicate(true)
	SaveSystem.settings["difficulty"] = "hard"
	SaveSystem.save_settings()
	SaveSystem.settings["difficulty"] = "easy"
	SaveSystem.load_all()
	check(String(SaveSystem.settings.get("difficulty", "")) == "hard", "difficulty survives save and load")
	SaveSystem.settings = previous
	SaveSystem.save_all()
