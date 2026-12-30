extends Node
## EventDirector: host-authoritative dynamic events that change the world.
## Events are announced to all players and must never block every route.

signal event_started(event_id: String, title: String, duration: float)
signal event_ended(event_id: String)

const EVENTS: Dictionary = {
	"search": {
		"title": "تفتيش مفاجئ للزنازين",
		"duration": 35.0,
		"weight": 3,
		"negative": true,
	},
	"patrol_change": {
		"title": "تغيير مسار الدورية",
		"duration": 60.0,
		"weight": 2,
		"negative": true,
	},
	"power_outage": {
		"title": "انقطاع كهرباء جزئي",
		"duration": 45.0,
		"weight": 2,
		"negative": false,
	},
	"blackout_lights": {
		"title": "إضاءة الطوارئ تعمل",
		"duration": 30.0,
		"weight": 1,
		"negative": false,
	},
	"fog": {
		"title": "ضباب كثيف",
		"duration": 50.0,
		"weight": 2,
		"negative": false,
	},
	"storm": {
		"title": "عاصفة بحرية",
		"duration": 60.0,
		"weight": 2,
		"negative": true,
	},
	"guard_shift": {
		"title": "تغيير مواعيد الحراسة",
		"duration": 45.0,
		"weight": 2,
		"negative": true,
	},
	"tight_security": {
		"title": "تشديد الرقابة",
		"duration": 40.0,
		"weight": 2,
		"negative": true,
	},
	"lockdown": {
		"title": "إغلاق مؤقت لممر",
		"duration": 25.0,
		"weight": 1,
		"negative": true,
	},
	"lucky_window": {
		"title": "فرصة نادرة: الحارس مشغول",
		"duration": 35.0,
		"weight": 2,
		"negative": false,
	},
	"false_alarm": {
		"title": "إنذار غير متوقع",
		"duration": 20.0,
		"weight": 1,
		"negative": true,
	},
}

var enabled: bool = false
var active_events: Dictionary = {}  # event_id -> time_left
var _next_event_in: float = 50.0
var _rng := RandomNumberGenerator.new()
var _last_event: String = ""
## Set by the game world so the director can pick valid events.
var allow_boat_events: bool = false
var current_day: int = 1


func reset(seed_value: int, day_number: int) -> void:
	active_events.clear()
	current_day = day_number
	_rng.seed = seed_value
	_last_event = ""
	_next_event_in = _rng.randf_range(35.0, 60.0)
	allow_boat_events = day_number == 7
	enabled = true


func stop() -> void:
	enabled = false
	for id in active_events.keys():
		event_ended.emit(id)
	active_events.clear()


func _process(delta: float) -> void:
	if not enabled or not NetworkManager.is_host():
		return
	for id in active_events.keys():
		active_events[id] = float(active_events[id]) - delta
		if float(active_events[id]) <= 0.0:
			active_events.erase(id)
			event_ended.emit(id)
			if NetworkManager.mode == NetworkManager.Mode.SOLO or multiplayer.multiplayer_peer == null:
				_rpc_event_ended(id)
			else:
				_rpc_event_ended.rpc(id)
	_next_event_in -= delta
	if _next_event_in <= 0.0:
		_trigger_random_event()


func is_active(event_id: String) -> bool:
	return active_events.has(event_id)


func _trigger_random_event() -> void:
	_next_event_in = _rng.randf_range(45.0, 85.0)
	var candidates: Array[String] = []
	var total_weight := 0
	for id in EVENTS:
		var def: Dictionary = EVENTS[id]
		if id == _last_event:
			continue
		if (id == "storm" or id == "fog") and not allow_boat_events:
			continue
		if id == "search" and current_day > 3:
			continue
		if id == "lucky_window" and current_day > 6:
			continue
		candidates.append(id)
		total_weight += int(def.get("weight", 1))
	if candidates.is_empty():
		return
	var pick := _rng.randi_range(1, total_weight)
	for id in candidates:
		pick -= int(EVENTS[id].get("weight", 1))
		if pick <= 0:
			_start_event(id)
			return


func _start_event(event_id: String) -> void:
	if not EVENTS.has(event_id):
		return
	var def: Dictionary = EVENTS[event_id]
	_last_event = event_id
	active_events[event_id] = float(def["duration"])
	if NetworkManager.mode == NetworkManager.Mode.SOLO or multiplayer.multiplayer_peer == null:
		_rpc_event_started(event_id, String(def["title"]), float(def["duration"]))
	else:
		_rpc_event_started.rpc(event_id, String(def["title"]), float(def["duration"]))


@rpc("authority", "call_local", "reliable")
func _rpc_event_started(event_id: String, title: String, duration: float) -> void:
	event_started.emit(event_id, title, duration)


@rpc("authority", "call_local", "reliable")
func _rpc_event_ended(event_id: String) -> void:
	event_ended.emit(event_id)


## Host-only helper used by the boat stage.
func force_event(event_id: String) -> void:
	if NetworkManager.is_host() and EVENTS.has(event_id):
		_start_event(event_id)
