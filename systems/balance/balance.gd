class_name Balance
extends RefCounted
## Balance: pure formulas and tunables for difficulty, guards, items and boat.
## Keeping the math here makes the game easy to tune and easy to test.

const DIFFICULTY_IDS: Array[String] = ["easy", "normal", "hard"]
const DIFFICULTY_NAMES: Dictionary = {"easy": "سهل", "normal": "متوسط", "hard": "صعب"}
## How fast guards notice a player, per difficulty.
const DIFFICULTY_AWARENESS: Dictionary = {"easy": 0.78, "normal": 1.0, "hard": 1.22}
## How strong the alarm reaction is, per difficulty (1.0 = normal).
const DIFFICULTY_ALARM: Dictionary = {"easy": 0.9, "normal": 1.0, "hard": 1.12}
## Extra detection factor applied at day 7 (the escape is the hardest day).
const FINAL_DAY_PRESSURE: float = 1.12

const GUARD_DAY_BASE: float = 0.55
const GUARD_DAY_STEP: float = 0.08
const GUARD_DAY_MAX: float = 1.45
const HEARING_DAY_STEP: float = 0.045
const ITEM_SLOWDOWN_PER_WEIGHT: float = 0.06
const ITEM_SLOWDOWN_MIN: float = 0.6


static func sanity_difficulty(difficulty: String) -> String:
	return difficulty if DIFFICULTY_AWARENESS.has(difficulty) else "normal"


static func difficulty_from_settings() -> String:
	var raw := "normal"
	var loop := Engine.get_main_loop()
	if loop != null and loop is SceneTree:
		var root := (loop as SceneTree).root
		if root != null:
			var ss: Node = root.get_node_or_null("SaveSystem")
			if ss != null:
				var saved = ss.get("settings")
				if saved is Dictionary:
					raw = String((saved as Dictionary).get("difficulty", "normal"))
	return sanity_difficulty(raw)


static func difficulty_label(difficulty: String) -> String:
	return String(DIFFICULTY_NAMES.get(sanity_difficulty(difficulty), "متوسط"))


static func difficulty_awareness(difficulty: String) -> float:
	return float(DIFFICULTY_AWARENESS.get(sanity_difficulty(difficulty), 1.0))


static func difficulty_alarm(difficulty: String) -> float:
	return float(DIFFICULTY_ALARM.get(sanity_difficulty(difficulty), 1.0))


## Guards wake up faster on later days. Day 1 is the easiest, day 7 the hardest.
static func guard_day_scale(day_number: int) -> float:
	var d := clampi(day_number, 1, 7)
	return clampf(GUARD_DAY_BASE + GUARD_DAY_STEP * float(d - 1), GUARD_DAY_BASE, GUARD_DAY_MAX)


## Guards hear a little better on later days.
static func guard_hearing_multiplier(day_number: int) -> float:
	var d := clampi(day_number, 1, 7)
	return 1.0 + HEARING_DAY_STEP * float(d - 1)


## Awareness gained per second when a player is inside the vision cone with a clear line.
static func awareness_rate(dist: float, vision_range: float, light_factor: float, crouching: bool, noise_level: float, scale_multiplier: float = 1.0) -> float:
	if dist > vision_range or vision_range <= 0.0:
		return 0.0
	var dist_factor: float = clampf(1.0 - dist / vision_range, 0.0, 1.0)
	var stance_factor: float = 0.55 if crouching else 1.0
	var noise_factor: float = 1.0 + clampf(noise_level, 0.0, 1.0) * 0.3
	return (0.55 + dist_factor * 1.9) * clampf(light_factor, 0.2, 2.0) * stance_factor * noise_factor * maxf(0.1, scale_multiplier)


## Combined guard scale for a day: day curve, difficulty and the optional security event.
static func guard_scale_for_day(day_number: int, difficulty: String, security_boost: bool = false) -> float:
	var scale_value := guard_day_scale(day_number) * difficulty_awareness(difficulty)
	if security_boost:
		scale_value *= 1.35
	return scale_value


## Movement slowdown factor while carrying an item of the given weight.
static func item_slowdown(weight: int) -> float:
	return clampf(1.0 - ITEM_SLOWDOWN_PER_WEIGHT * float(maxi(0, weight)), ITEM_SLOWDOWN_MIN, 1.0)


## Escape boat: engine heat added per second at full throttle, minus cooling.
static func boat_heat_delta(throttle: float) -> float:
	return clampf(throttle, 0.0, 1.0) * 2.4 - 0.85
