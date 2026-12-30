extends Node
## GameState: shared hub for campaign data, session data and global signals.
## Persistent data survives a failed day. Temporary data is reset on retry.

signal campaign_changed
signal day_started(day: int)
signal day_time_changed(time_left: float, total: float)
signal day_failed(day: int, reason: String)
signal day_completed(day: int)
signal campaign_won
signal alarm_changed(level: int)
signal notification(text: String)
signal objective_changed

const MAX_PLAYERS: int = 4
const DAYS: int = 7
## Days 1-6 last 10 minutes. Day 7 (the escape) lasts 15 minutes.
const DAY_DURATIONS: Array[float] = [600.0, 600.0, 600.0, 600.0, 600.0, 600.0, 900.0]
const ALARM_NAMES: Array[String] = [
	"غير منتبه", "مشتبه به", "تحقيق", "إنذار", "مطاردة نشطة"
]

var day: int = 1
var alarm_level: int = 0
var discoveries: Dictionary = {}
var objectives_done: Dictionary = {}
var resources_done: Dictionary = {}
var session_active: bool = false
var last_fail_reason: String = ""

## Runtime references (set by the game world scene).
var game_world: Node = null
var local_player: Node = null


func _ready() -> void:
	# Input actions are registered in code so the project stays portable
	# between desktop testing and Android touch builds.
	_register_actions()


func _register_actions() -> void:
	var keys: Dictionary = {
		"move_forward": [KEY_W, KEY_UP],
		"move_back": [KEY_S, KEY_DOWN],
		"move_left": [KEY_A, KEY_LEFT],
		"move_right": [KEY_D, KEY_RIGHT],
		"sprint": [KEY_SHIFT],
		"crouch": [KEY_CTRL, KEY_C],
		"jump": [KEY_SPACE],
		"interact": [KEY_E],
		"drop_item": [KEY_G],
		"use_item": [KEY_F],
		"pause": [KEY_ESCAPE],
	}
	for action in keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for code in keys[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = code
			InputMap.action_add_event(action, ev)
	if not InputMap.has_action("ui_cancel"):
		InputMap.add_action("ui_cancel")


## Campaign data that must survive a failed day.
func persistent_snapshot() -> Dictionary:
	return {
		"day": day,
		"discoveries": discoveries.duplicate(true),
		"objectives_done": objectives_done.duplicate(true),
		"resources_done": resources_done.duplicate(true),
	}


func load_persistent(data: Dictionary) -> void:
	day = clampi(int(data.get("day", 1)), 1, DAYS)
	discoveries = data.get("discoveries", {})
	objectives_done = data.get("objectives_done", {})
	resources_done = data.get("resources_done", {})
	campaign_changed.emit()


## Temporary data that resets when a day is retried.
func reset_temporary() -> void:
	alarm_level = 0
	last_fail_reason = ""
	alarm_changed.emit(0)
	objective_changed.emit()


func new_campaign() -> void:
	day = 1
	discoveries = {}
	objectives_done = {}
	resources_done = {}
	reset_temporary()
	SaveSystem.save_campaign(persistent_snapshot())
	campaign_changed.emit()


func day_duration(for_day: int = -1) -> float:
	var d := for_day if for_day > 0 else day
	return DAY_DURATIONS[clampi(d - 1, 0, DAYS - 1)]


func set_alarm(level: int) -> void:
	var clamped := clampi(level, 0, 4)
	if clamped == alarm_level:
		return
	alarm_level = clamped
	alarm_changed.emit(alarm_level)


func notify(text: String) -> void:
	notification.emit(text)


func mark_objective(id: String) -> void:
	objectives_done[id] = true
	objective_changed.emit()
