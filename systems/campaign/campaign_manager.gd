extends Node
class_name CampaignManager
## Campaign timer and day flow. The host owns the clock and every decision.
## Failure retries only the current day; earlier progress stays saved.

signal timer_updated(time_left: float, total: float)
signal day_intro(day: int, title: String, description: String)
signal day_failed_ui(day: int, reason: String)
signal day_completed_ui(day: int)
signal campaign_won_ui

const DAY_TITLES: Array[String] = [
	"الاستكشاف",
	"جمع المعلومات",
	"اكتشاف فرص الهروب",
	"التحضير والتجارب",
	"استكمال الموارد",
	"التحضير النهائي",
	"تنفيذ الهروب",
]
const DAY_DESCRIPTIONS: Array[String] = [
	"تعرّف على السجن وعنابره واقرأ ملفين من ملفات السجن.",
	"اجمع معلومات عن دوريات الحراس وكاميرات المراقبة.",
	"اكتشف الميناء وافحص قارب النجاة.",
	"اجمع عنصرين من عناصر الهروب الأربعة.",
	"استكمل جميع عناصر الهروب الأربعة.",
	"ثبّت ثلاثة عناصر على الأقل في القارب.",
	"اصعد القارب مع الفريق ونفّذ الهروب إلى المنارة قبل انتهاء الوقت.",
]

var time_left: float = 0.0
var total_time: float = 0.0
var running: bool = false
var intro_time: float = 0.0
var _sync_accum: float = 0.0
var _failed_announced: bool = false


func start_day(day_number: int, _is_retry: bool) -> void:
	total_time = GameState.day_duration(day_number)
	time_left = total_time
	_running_local(true)
	_failed_announced = false
	intro_time = 3.0
	timer_updated.emit(time_left, total_time)
	var idx := clampi(day_number - 1, 0, DAY_TITLES.size() - 1)
	day_intro.emit(day_number, String(DAY_TITLES[idx]), String(DAY_DESCRIPTIONS[idx]))


func _running_local(value: bool) -> void:
	running = value


func _process(delta: float) -> void:
	if intro_time > 0.0:
		intro_time = maxf(0.0, intro_time - delta)
	if not running:
		return
	if not NetworkManager.is_host():
		return
	time_left = maxf(0.0, time_left - delta)
	timer_updated.emit(time_left, total_time)
	if NetworkManager.mode != NetworkManager.Mode.SOLO and multiplayer.multiplayer_peer != null:
		_sync_accum += delta
		if _sync_accum >= 0.5:
			_sync_accum = 0.0
			_rpc_sync_time.rpc(time_left, total_time)
	if time_left <= 0.0:
		var reason := "انتهى الوقت قبل تحقيق هدف اليوم."
		if GameState.day == 7:
			reason = "انتهى الوقت. فشلت عملية الهروب."
		fail_day(reason)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_time(left: float, total: float) -> void:
	time_left = left
	total_time = total
	timer_updated.emit(time_left, total_time)


func fail_day(reason: String) -> void:
	if not NetworkManager.is_host() or not running:
		return
	running = false
	if NetworkManager.mode == NetworkManager.Mode.SOLO or multiplayer.multiplayer_peer == null:
		_rpc_fail(GameState.day, reason)
	else:
		_rpc_fail.rpc(GameState.day, reason)


@rpc("authority", "call_local", "reliable")
func _rpc_fail(day_number: int, reason: String) -> void:
	running = false
	GameState.last_fail_reason = reason
	GameState.session_active = false
	AudioManager.play("fail")
	AudioManager.play_music("fail")
	day_failed_ui.emit(day_number, reason)


func complete_day() -> void:
	if not NetworkManager.is_host() or not running:
		return
	running = false
	var solo := NetworkManager.mode == NetworkManager.Mode.SOLO or multiplayer.multiplayer_peer == null
	if GameState.day >= GameState.DAYS:
		if solo:
			_rpc_win()
		else:
			_rpc_win.rpc()
	else:
		if solo:
			_rpc_day_complete(GameState.day)
		else:
			_rpc_day_complete.rpc(GameState.day)


@rpc("authority", "call_local", "reliable")
func _rpc_day_complete(day_number: int) -> void:
	running = false
	GameState.mark_objective("day%d" % day_number)
	SaveSystem.save_campaign(GameState.persistent_snapshot())
	AudioManager.play("win")
	day_completed_ui.emit(day_number)


func request_retry_day() -> void:
	if NetworkManager.mode == NetworkManager.Mode.CLIENT:
		rpc_id(1, "_rpc_request_retry")
	elif NetworkManager.is_host():
		_host_retry()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_retry() -> void:
	if multiplayer.is_server():
		_host_retry()


func _host_retry() -> void:
	if NetworkManager.mode == NetworkManager.Mode.SOLO or multiplayer.multiplayer_peer == null:
		_rpc_apply_retry(GameState.day)
	else:
		_rpc_apply_retry.rpc(GameState.day)


@rpc("authority", "call_local", "reliable")
func _rpc_apply_retry(day_number: int) -> void:
	if GameState.game_world != null:
		GameState.game_world.start_day(day_number, true)


func request_next_day() -> void:
	if NetworkManager.mode == NetworkManager.Mode.CLIENT:
		rpc_id(1, "_rpc_request_next")
	elif NetworkManager.is_host():
		_host_next()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_next() -> void:
	if multiplayer.is_server():
		_host_next()


func _host_next() -> void:
	var next_day := mini(GameState.day + 1, GameState.DAYS)
	if NetworkManager.mode == NetworkManager.Mode.SOLO or multiplayer.multiplayer_peer == null:
		_rpc_apply_next(next_day)
	else:
		_rpc_apply_next.rpc(next_day)


@rpc("authority", "call_local", "reliable")
func _rpc_apply_next(next_day: int) -> void:
	GameState.day = next_day
	SaveSystem.save_campaign(GameState.persistent_snapshot())
	if GameState.game_world != null:
		GameState.game_world.start_day(next_day, false)


@rpc("authority", "call_local", "reliable")
func _rpc_win() -> void:
	running = false
	GameState.session_active = false
	GameState.mark_objective("day7")
	GameState.set_alarm(0)
	SaveSystem.save_campaign(GameState.persistent_snapshot())
	AudioManager.play("win")
	AudioManager.play_music("win")
	AudioManager.stop_music()
	campaign_won_ui.emit()
	GameState.campaign_won.emit()


func format_time(seconds: float) -> String:
	var s := int(maxf(0.0, seconds))
	return "%02d:%02d" % [s / 60, s % 60]
