extends Node
## SaveSystem: local JSON save for settings and persistent campaign data.
## Missing or damaged files never crash the game; defaults are used instead.

const SAVE_PATH: String = "user://zhei_save.json"
const DEFAULT_SETTINGS: Dictionary = {
	"master_volume": 1.0,
	"music_volume": 0.8,
	"sfx_volume": 0.9,
	"ambience_volume": 0.85,
	"camera_sensitivity": 1.0,
	"joystick_scale": 1.0,
	"button_scale": 1.0,
	"button_opacity": 0.85,
	"invert_y": false,
	"vibration": true,
	"graphics": "medium",
	"resolution_scale": 1.0,
	"shadows": true,
	"fps_limit": 30,
	"player_name": "سجين",
}
var settings: Dictionary = {}
var campaign: Dictionary = {}


func _ready() -> void:
	load_all()


func load_all() -> void:
	settings = DEFAULT_SETTINGS.duplicate(true)
	campaign = {}
	if not FileAccess.file_exists(SAVE_PATH):
		apply_settings()
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		apply_settings()
		return
	var raw := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Save file is damaged. Defaults are used.")
		apply_settings()
		return
	var saved_settings = parsed.get("settings", {})
	if typeof(saved_settings) == TYPE_DICTIONARY:
		for k in DEFAULT_SETTINGS:
			if saved_settings.has(k):
				settings[k] = saved_settings[k]
	var saved_campaign = parsed.get("campaign", {})
	if typeof(saved_campaign) == TYPE_DICTIONARY:
		campaign = saved_campaign
	apply_settings()


func apply_settings() -> void:
	if AudioManager != null and AudioManager.has_method("apply_volumes"):
		AudioManager.apply_volumes()
	_apply_graphics()


func _apply_graphics() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var scale := float(settings.get("resolution_scale", 1.0))
	vp.scaling_3d_scale = clampf(scale, 0.5, 1.0)
	var fps := int(settings.get("fps_limit", 30))
	Engine.max_fps = fps if fps > 0 else 0
	# On mobile renderer we can lower shadow quality at runtime.
	vp.positional_shadow_atlas_size = 2048 if settings.get("shadows", true) else 0
	vp.msaa_3d = Viewport.MSAA_2X if settings.get("graphics", "medium") == "high" else Viewport.MSAA_DISABLED


func save_all() -> void:
	var payload := {"settings": settings, "campaign": campaign}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("Cannot write save file.")
		return
	f.store_string(JSON.stringify(payload, "\t"))
	f.close()


func save_settings() -> void:
	apply_settings()
	save_all()


func save_campaign(data: Dictionary) -> void:
	campaign = data.duplicate(true)
	save_all()


func load_campaign() -> Dictionary:
	return campaign.duplicate(true)


func has_campaign() -> bool:
	return not campaign.is_empty() and int(campaign.get("day", 1)) >= 1
