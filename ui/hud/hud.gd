class_name HUD
extends CanvasLayer
## In-game Arabic HUD: day, timer, objective, alarm, team status, prompt,
## inventory, touch controls, boat panel, day intro, fail and win screens.

var world: Node3D
var player: GamePlayer
var campaign: CampaignManager

var _look_area: Control
var _joystick: VirtualJoystick
var _prompt_panel: PanelContainer
var _prompt_label: Label
var _interact_btn: Button
var _day_label: Label
var _timer_label: Label
var _alarm_label: Label
var _objective_label: Label
var _item_label: Label
var _team_label: Label
var _note_label: Label
var _boat_panel: PanelContainer
var _boat_label: Label
var _intro_panel: PanelContainer
var _intro_title: Label
var _intro_desc: Label
var _downed_panel: PanelContainer
var _downed_label: Label
var _fail_screen: FailScreen
var _results_screen: ResultsScreen
var _sprint_btn: Button
var _crouch_btn: Button
var _stamina_bar: ProgressBar
var _note_timer: float = 0.0
var _intro_timer: float = 0.0


func setup(p_world: Node3D, p_player: GamePlayer, p_campaign: CampaignManager) -> void:
	world = p_world
	player = p_player
	campaign = p_campaign
	layer = 10
	_build()
	connect_signals()


func connect_signals() -> void:
	GameState.notification.connect(show_note)
	GameState.day_started.connect(_on_day_started)
	if campaign != null:
		campaign.day_intro.connect(_on_day_intro)
		campaign.day_failed_ui.connect(_on_day_failed)
		campaign.day_completed_ui.connect(_on_day_completed)
		campaign.campaign_won_ui.connect(_on_campaign_won)
	if player != null:
		player.prompt_changed.connect(_on_prompt_changed)
		player.inventory_changed.connect(_refresh_item)
		player.downed_changed.connect(_refresh_downed)


# ---------------------------------------------------------------------------
# Build UI
# ---------------------------------------------------------------------------

func _build() -> void:
	var sc := clampf(float(SaveSystem.settings.get("button_scale", 1.0)), 0.7, 1.4)

	# Touch look area (right side of the screen, below the top bar).
	_look_area = Control.new()
	_look_area.set_anchors_preset(Control.PRESET_FULL_RECT)
	_look_area.anchor_left = 0.4
	_look_area.anchor_top = 0.12
	_look_area.anchor_right = 1.0
	_look_area.anchor_bottom = 0.78
	_look_area.mouse_filter = Control.MOUSE_FILTER_STOP
	_look_area.gui_input.connect(_on_look_input)
	add_child(_look_area)

	_build_top_bar()
	_build_notes()
	_build_prompt(sc)
	_build_joystick()
	_build_buttons(sc)
	_build_boat_panel(sc)
	_build_intro()
	_build_downed()

	_fail_screen = FailScreen.new()
	add_child(_fail_screen)
	_fail_screen.retry_requested.connect(_on_retry_requested)

	_results_screen = ResultsScreen.new()
	add_child(_results_screen)
	_results_screen.menu_requested.connect(_on_menu_requested)


func _style(alpha: float = 0.8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.06, 0.08, 0.12, alpha)
	s.border_color = Color(0.75, 0.8, 0.88, 0.35)
	s.set_border_width_all(1)
	s.set_corner_radius_all(12)
	s.set_content_margin_all(10)
	return s


func _build_top_bar() -> void:
	var bar := PanelContainer.new()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = 14
	bar.offset_right = -14
	bar.offset_top = 10
	bar.offset_bottom = 64
	bar.add_theme_stylebox_override("panel", _style(0.72))
	add_child(bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	bar.add_child(row)

	_day_label = _label("اليوم 1", 24, Color(0.95, 0.85, 0.5))
	row.add_child(_day_label)
	_timer_label = _label("10:00", 26, Color(0.95, 0.95, 0.95))
	row.add_child(_timer_label)
	_alarm_label = _label("الانتباه: غير منتبه", 20, Color(0.75, 0.9, 0.75))
	row.add_child(_alarm_label)
	_objective_label = _label("", 20, Color(0.85, 0.9, 0.95))
	_objective_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_objective_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(_objective_label)
	_item_label = _label("العنصر: لا شيء", 20, Color(0.9, 0.8, 0.6))
	row.add_child(_item_label)

	# Sprint stamina bar (the tooltip is read by screen readers on desktop).
	_stamina_bar = ProgressBar.new()
	_stamina_bar.custom_minimum_size = Vector2(120, 14)
	_stamina_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_stamina_bar.show_percentage = false
	_stamina_bar.max_value = 100.0
	_stamina_bar.value = 100.0
	_stamina_bar.tooltip_text = "اللياقة"
	var stamina_fill := StyleBoxFlat.new()
	stamina_fill.bg_color = Color(0.35, 0.8, 0.72, 0.95)
	stamina_fill.set_corner_radius_all(4)
	var stamina_back := StyleBoxFlat.new()
	stamina_back.bg_color = Color(0.1, 0.13, 0.18, 0.8)
	stamina_back.set_corner_radius_all(4)
	_stamina_bar.add_theme_stylebox_override("fill", stamina_fill)
	_stamina_bar.add_theme_stylebox_override("background", stamina_back)
	row.add_child(_stamina_bar)

	# Team status (top right, under the bar).
	var team_panel := PanelContainer.new()
	team_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	team_panel.offset_left = -260
	team_panel.offset_right = -14
	team_panel.offset_top = 72
	team_panel.offset_bottom = 180
	team_panel.add_theme_stylebox_override("panel", _style(0.6))
	add_child(team_panel)
	_team_label = _label("", 17, Color(0.85, 0.9, 0.95))
	team_panel.add_child(_team_label)


func _build_notes() -> void:
	_note_label = _label("", 22, Color(1.0, 0.9, 0.6))
	_note_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_note_label.offset_left = -420
	_note_label.offset_right = 420
	_note_label.offset_top = 76
	_note_label.offset_bottom = 120
	_note_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_note_label)


func _build_prompt(sc: float) -> void:
	_prompt_panel = PanelContainer.new()
	_prompt_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt_panel.offset_left = -240
	_prompt_panel.offset_right = 240
	_prompt_panel.offset_top = -180
	_prompt_panel.offset_bottom = -70
	_prompt_panel.add_theme_stylebox_override("panel", _style(0.78))
	_prompt_panel.visible = false
	add_child(_prompt_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_prompt_panel.add_child(box)
	_prompt_label = _label("", 22, Color(1, 1, 1))
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_prompt_label)
	_interact_btn = _button("تفاعل", sc)
	_interact_btn.pressed.connect(_on_interact_pressed)
	box.add_child(_interact_btn)


func _build_joystick() -> void:
	_joystick = VirtualJoystick.new()
	_joystick.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_joystick.offset_left = 24
	_joystick.offset_top = -264
	_joystick.offset_right = 254
	_joystick.offset_bottom = -34
	add_child(_joystick)


func _build_buttons(sc: float) -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	grid.offset_left = -420
	grid.offset_top = -240
	grid.offset_right = -18
	grid.offset_bottom = -18
	add_child(grid)

	_sprint_btn = _button("ركض", sc)
	_sprint_btn.pressed.connect(_on_sprint_pressed)
	grid.add_child(_sprint_btn)
	_crouch_btn = _button("انحناء", sc)
	_crouch_btn.pressed.connect(_on_crouch_pressed)
	grid.add_child(_crouch_btn)
	var jump_btn := _button("قفز", sc)
	jump_btn.pressed.connect(_on_jump_pressed)
	grid.add_child(jump_btn)
	var use_btn := _button("استخدام", sc)
	use_btn.pressed.connect(_on_use_pressed)
	grid.add_child(use_btn)
	var drop_btn := _button("إسقاط", sc)
	drop_btn.pressed.connect(_on_drop_pressed)
	grid.add_child(drop_btn)
	var menu_btn := _button("القائمة", sc)
	menu_btn.pressed.connect(_on_menu_requested)
	grid.add_child(menu_btn)


func _build_boat_panel(sc: float) -> void:
	_boat_panel = PanelContainer.new()
	_boat_panel.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_boat_panel.offset_left = 14
	_boat_panel.offset_right = 380
	_boat_panel.offset_top = -170
	_boat_panel.offset_bottom = 170
	_boat_panel.add_theme_stylebox_override("panel", _style(0.82))
	_boat_panel.visible = false
	add_child(_boat_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_boat_panel.add_child(box)

	var title := _label("قارب النجاة RHIB", 22, Color(0.95, 0.85, 0.5))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_boat_label = _label("", 18, Color(0.9, 0.95, 1.0))
	box.add_child(_boat_label)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	box.add_child(grid)

	var throttle_btn := _button("تسريع", sc * 0.85)
	throttle_btn.button_down.connect(_on_throttle_down)
	throttle_btn.button_up.connect(_on_throttle_up)
	grid.add_child(throttle_btn)
	var left_btn := _button("يسار", sc * 0.85)
	left_btn.button_down.connect(_on_steer_left_down)
	left_btn.button_up.connect(_on_steer_left_up)
	grid.add_child(left_btn)
	var right_btn := _button("يمين", sc * 0.85)
	right_btn.button_down.connect(_on_steer_right_down)
	right_btn.button_up.connect(_on_steer_right_up)
	grid.add_child(right_btn)
	var bail_btn := _button("تفريغ المياه", sc * 0.85)
	bail_btn.pressed.connect(_on_bail_pressed)
	grid.add_child(bail_btn)
	var repair_btn := _button("إصلاح المحرك", sc * 0.85)
	repair_btn.pressed.connect(_on_repair_pressed)
	grid.add_child(repair_btn)
	var leave_btn := _button("إنزال", sc * 0.85)
	leave_btn.pressed.connect(_on_leave_boat_pressed)
	grid.add_child(leave_btn)


func _build_intro() -> void:
	_intro_panel = PanelContainer.new()
	_intro_panel.set_anchors_preset(Control.PRESET_CENTER)
	_intro_panel.offset_left = -380
	_intro_panel.offset_right = 380
	_intro_panel.offset_top = -130
	_intro_panel.offset_bottom = 70
	_intro_panel.add_theme_stylebox_override("panel", _style(0.85))
	_intro_panel.visible = false
	add_child(_intro_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_intro_panel.add_child(box)
	_intro_title = _label("اليوم الأول", 44, Color(0.95, 0.85, 0.5))
	_intro_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_intro_title)
	_intro_desc = _label("", 22, Color(0.9, 0.93, 0.96))
	_intro_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_intro_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_intro_desc)


func _build_downed() -> void:
	_downed_panel = PanelContainer.new()
	_downed_panel.set_anchors_preset(Control.PRESET_CENTER)
	_downed_panel.offset_left = -300
	_downed_panel.offset_right = 300
	_downed_panel.offset_top = -50
	_downed_panel.offset_bottom = 50
	_downed_panel.add_theme_stylebox_override("panel", _style(0.85))
	_downed_panel.visible = false
	add_child(_downed_panel)
	_downed_label = _label("أنت مصاب! بانتظار إنقاذ الزميل...", 24, Color(1.0, 0.55, 0.45))
	_downed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_downed_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_downed_panel.add_child(_downed_label)


func _label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String, sc: float) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(120 * sc, 64 * sc)
	b.add_theme_font_size_override("font_size", int(21 * sc))
	var op := clampf(float(SaveSystem.settings.get("button_opacity", 0.85)), 0.2, 1.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.14, 0.2, op)
	style.border_color = Color(0.8, 0.86, 0.95, 0.45)
	style.set_border_width_all(1)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(6)
	b.add_theme_stylebox_override("normal", style)
	var hover := style.duplicate()
	hover.bg_color = Color(0.16, 0.22, 0.3, op)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", hover)
	return b


# ---------------------------------------------------------------------------
# Input handlers
# ---------------------------------------------------------------------------

func _on_look_input(event: InputEvent) -> void:
	if player == null:
		return
	if event is InputEventScreenDrag:
		player.apply_touch_look(event.relative)
	elif event is InputEventMouseMotion and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			player.apply_touch_look(event.relative)


func _on_interact_pressed() -> void:
	if player != null:
		player.try_interact()


func _on_sprint_pressed() -> void:
	if player != null:
		player.toggle_sprint()


func _on_crouch_pressed() -> void:
	if player != null:
		player.toggle_crouch()


func _on_jump_pressed() -> void:
	if player != null:
		player.jump()


func _on_use_pressed() -> void:
	if player != null:
		player.use_item()


func _on_drop_pressed() -> void:
	if player != null:
		player.drop_item()


func _on_throttle_down() -> void:
	if player != null:
		player.boat_throttle_input = 1.0


func _on_throttle_up() -> void:
	if player != null:
		player.boat_throttle_input = 0.0


func _on_steer_left_down() -> void:
	if player != null:
		player.boat_steer_input = -1.0


func _on_steer_left_up() -> void:
	if player != null and player.boat_steer_input < 0.0:
		player.boat_steer_input = 0.0


func _on_steer_right_down() -> void:
	if player != null:
		player.boat_steer_input = 1.0


func _on_steer_right_up() -> void:
	if player != null and player.boat_steer_input > 0.0:
		player.boat_steer_input = 0.0


func _on_bail_pressed() -> void:
	if player != null and player.seated_boat != null:
		player.seated_boat.request_bail()


func _on_repair_pressed() -> void:
	if player != null and player.seated_boat != null:
		player.seated_boat.request_repair()


func _on_leave_boat_pressed() -> void:
	if player != null and player.seated_boat != null:
		player.seated_boat.request_leave(player)


func _on_retry_requested() -> void:
	if campaign != null:
		campaign.request_retry_day()


func _on_menu_requested() -> void:
	if world != null and world.has_method("leave_to_menu"):
		world.leave_to_menu()


# ---------------------------------------------------------------------------
# Signals from game
# ---------------------------------------------------------------------------

func show_note(text: String) -> void:
	_note_label.text = text
	_note_timer = 4.0


func _on_prompt_changed(prompt: String) -> void:
	_prompt_panel.visible = prompt != "" and not (player != null and player.downed)
	_prompt_label.text = prompt
	_interact_btn.visible = prompt != ""


func _refresh_item() -> void:
	if player == null:
		return
	var id := player.inventory.held_item
	_item_label.text = "العنصر: %s" % (ItemCatalog.display_name(id) if id != "" else "لا شيء")


func _refresh_downed() -> void:
	if player == null:
		return
	_downed_panel.visible = player.downed
	_prompt_panel.visible = false


func _on_day_started(day_number: int) -> void:
	_day_label.text = "اليوم %d" % day_number
	_refresh_item()
	_refresh_downed()


func _on_day_intro(day_number: int, title: String, description: String) -> void:
	var ordinals: Array[String] = ["الأول", "الثاني", "الثالث", "الرابع", "الخامس", "السادس", "السابع"]
	_intro_title.text = "اليوم %s: %s" % [ordinals[clampi(day_number - 1, 0, 6)], title]
	_intro_desc.text = description
	_intro_panel.visible = true
	_intro_timer = 3.2
	_day_label.text = "اليوم %d" % day_number


func _on_day_completed(day_number: int) -> void:
	show_note("أحسنت! أكملت اليوم %d. جارٍ الانتقال إلى اليوم التالي..." % day_number)
	if campaign != null:
		campaign.request_next_day()


func _on_day_failed(day_number: int, reason: String) -> void:
	show_fail(day_number, reason)


func show_fail(day_number: int, reason: String, is_host_override: int = -1) -> void:
	var is_host := NetworkManager.is_host()
	if is_host_override >= 0:
		is_host = is_host_override == 1
	var report_text := ""
	if world != null and world.has_method("build_day_report"):
		report_text = String(world.build_day_report(day_number))
	_fail_screen.show_fail(day_number, reason, report_text, is_host and NetworkManager.mode != NetworkManager.Mode.CLIENT)


func _on_campaign_won() -> void:
	var details := "أكمل الفريق الحملة كاملة (7 أيام) ووصل إلى البر قرب المنارة."
	if world != null and world.has_method("build_win_report"):
		details = String(world.build_win_report())
	_results_screen.show_results(details)


# ---------------------------------------------------------------------------
# Per-frame updates
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _note_timer > 0.0:
		_note_timer -= delta
		if _note_timer <= 0.0:
			_note_label.text = ""
	if _intro_timer > 0.0:
		_intro_timer -= delta
		if _intro_timer <= 0.0:
			_intro_panel.visible = false
	if player == null:
		return
	if campaign != null:
		_timer_label.text = campaign.format_time(campaign.time_left)
	var alarm_names: Array[String] = GameState.ALARM_NAMES
	var level := clampi(GameState.alarm_level, 0, 4)
	_alarm_label.text = "الانتباه: %s" % alarm_names[level]
	var alarm_colors: Array[Color] = [
		Color(0.75, 0.9, 0.75), Color(0.95, 0.9, 0.55), Color(0.95, 0.7, 0.4),
		Color(0.95, 0.45, 0.35), Color(1.0, 0.25, 0.25),
	]
	_alarm_label.add_theme_color_override("font_color", alarm_colors[level])
	if _stamina_bar != null and player.stamina != null:
		var stamina_ratio := player.stamina.ratio()
		_stamina_bar.value = stamina_ratio * 100.0
		_stamina_bar.modulate = Color(1.0, 0.55, 0.45) if stamina_ratio < 0.25 else Color.WHITE
	if world != null and world.has_method("get_objective_text"):
		_objective_label.text = "الهدف: %s" % String(world.get_objective_text())

	if world != null and world.has_method("get_team_status_text"):
		_team_label.text = String(world.get_team_status_text())

	# Player touch input.
	if _joystick != null:
		player.touch_move = _joystick.value if _joystick.value.length() > 0.08 else Vector2.ZERO

	# Boat panel.
	var seated := player.seated_boat != null and is_instance_valid(player.seated_boat)
	_boat_panel.visible = seated
	if seated:
		var boat: EscapeBoat = player.seated_boat
		_boat_label.text = "الدور: %s\n%s\n%s\n%s\nالسرعة: %s" % [
			EscapeBoat.ROLE_NAMES.get(player.boat_role, player.boat_role),
			boat.fuel_text(), boat.engine_temperature_text(), boat.water_text(), boat.speed_text(),
		]

	# Downed countdown.
	if player.downed:
		_downed_panel.visible = true
		_downed_label.text = "أنت مصاب! بانتظار إنقاذ الزميل...\n%d ثانية" % int(maxf(0.0, player.downed_timer))
	else:
		_downed_panel.visible = false
