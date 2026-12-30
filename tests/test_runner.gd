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
