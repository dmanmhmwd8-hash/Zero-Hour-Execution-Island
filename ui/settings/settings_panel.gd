class_name SettingsPanel
extends Control
## Arabic settings overlay: audio, graphics, touch controls and player name.

var _rows: VBoxContainer
var _name_edit: LineEdit


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	_build()


func _build() -> void:
	# Keep the real menu panorama visible behind the panel (0.62 shade).
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.015, 0.025, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -440
	panel.offset_right = 440
	panel.offset_top = -330
	panel.offset_bottom = 330
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.09, 0.13, 0.97)
	style.border_color = Color(0.8, 0.75, 0.5, 0.6)
	style.set_border_width_all(2)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(22)
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	panel.add_child(outer)

	var title := Label.new()
	title.text = "الإعدادات"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(0.95, 0.82, 0.42))
	outer.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)

	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 8)
	scroll.add_child(_rows)

	_name_edit = LineEdit.new()
	_name_edit.text = str(SaveSystem.settings.get("player_name", "سجين"))
	_name_edit.custom_minimum_size = Vector2(240, 44)
	_name_edit.text_submitted.connect(func(t): _apply_setting("player_name", t.strip_edges()))
	_name_edit.focus_exited.connect(func(): _apply_setting("player_name", _name_edit.text.strip_edges()))
	_add_row("اسم اللاعب", _name_edit)

	_add_slider("الصوت العام", "master_volume", 0.0, 1.0, 0.05)
	_add_slider("الموسيقى", "music_volume", 0.0, 1.0, 0.05)
	_add_slider("المؤثرات الصوتية", "sfx_volume", 0.0, 1.0, 0.05)
	_add_slider("أصوات البيئة", "ambience_volume", 0.0, 1.0, 0.05)
	_add_slider("حساسية الكاميرا", "camera_sensitivity", 0.3, 2.5, 0.1)
	_add_slider("حجم عصا الحركة", "joystick_scale", 0.6, 1.6, 0.1)
	_add_slider("حجم الأزرار", "button_scale", 0.7, 1.4, 0.05)
	_add_slider("شفافية الأزرار", "button_opacity", 0.2, 1.0, 0.05)
	_add_slider("دقة العرض (Resolution Scale)", "resolution_scale", 0.5, 1.0, 0.05)

	_add_check("عكس المحور الرأسي", "invert_y")
	_add_check("الاهتزاز", "vibration")
	_add_check("الظلال", "shadows")

	var gfx := OptionButton.new()
	gfx.add_item("منخفضة", 0)
	gfx.add_item("متوسطة", 1)
	gfx.add_item("عالية", 2)
	var cur_g: String = str(SaveSystem.settings.get("graphics", "medium"))
	gfx.selected = 0 if cur_g == "low" else (2 if cur_g == "high" else 1)
	gfx.item_selected.connect(_on_graphics_selected)
	gfx.custom_minimum_size = Vector2(220, 44)
	_add_row("جودة الرسوميات", gfx)

	var diff := OptionButton.new()
	for i in Balance.DIFFICULTY_IDS.size():
		diff.add_item(String(Balance.DIFFICULTY_NAMES[Balance.DIFFICULTY_IDS[i]]), i)
	diff.selected = maxi(0, Balance.DIFFICULTY_IDS.find(Balance.sanity_difficulty(str(SaveSystem.settings.get("difficulty", "normal")))))
	diff.item_selected.connect(func(idx): _apply_setting("difficulty", Balance.DIFFICULTY_IDS[idx]))
	diff.custom_minimum_size = Vector2(220, 44)
	_add_row("مستوى الصعوبة", diff)

	var fps := OptionButton.new()
	fps.add_item("30 إطاراً", 0)
	fps.add_item("60 إطاراً", 1)
	fps.selected = 1 if int(SaveSystem.settings.get("fps_limit", 30)) >= 60 else 0
	fps.item_selected.connect(_on_fps_selected)
	fps.custom_minimum_size = Vector2(220, 44)
	_add_row("حد الإطارات", fps)

	var close := Button.new()
	close.text = "إغلاق"
	close.custom_minimum_size = Vector2(220, 58)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.add_theme_font_size_override("font_size", 24)
	close.pressed.connect(func(): visible = false)
	outer.add_child(close)


func _add_row(label_text: String, control: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	var l := Label.new()
	l.text = label_text
	l.custom_minimum_size = Vector2(300, 0)
	l.add_theme_font_size_override("font_size", 21)
	l.add_theme_color_override("font_color", Color(0.85, 0.9, 0.95))
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	_rows.add_child(row)


func _add_slider(label_text: String, key: String, min_value: float, max_value: float, step: float) -> void:
	var s := HSlider.new()
	s.min_value = min_value
	s.max_value = max_value
	s.step = step
	s.value = float(SaveSystem.settings.get(key, min_value))
	s.custom_minimum_size = Vector2(260, 36)
	var value_label := Label.new()
	value_label.text = "%.2f" % s.value
	value_label.custom_minimum_size = Vector2(60, 0)
	value_label.add_theme_font_size_override("font_size", 18)
	s.value_changed.connect(func(v):
		value_label.text = "%.2f" % v
		_apply_setting(key, v))
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.add_child(s)
	box.add_child(value_label)
	_add_row(label_text, box)


func _add_check(label_text: String, key: String) -> void:
	var c := CheckBox.new()
	c.button_pressed = bool(SaveSystem.settings.get(key, false))
	c.text = "مفعّل"
	c.add_theme_font_size_override("font_size", 20)
	c.toggled.connect(func(pressed): _apply_setting(key, pressed))
	_add_row(label_text, c)


func _on_graphics_selected(idx: int) -> void:
	var names := ["low", "medium", "high"]
	_apply_setting("graphics", names[idx])


func _on_fps_selected(idx: int) -> void:
	_apply_setting("fps_limit", 60 if idx == 1 else 30)


func _apply_setting(key: String, value: Variant) -> void:
	if key == "player_name" and String(value) == "":
		value = "سجين"
	SaveSystem.settings[key] = value
	SaveSystem.save_settings()
	if key == "player_name":
		NetworkManager.set_local_name(String(value))


func open() -> void:
	_name_edit.text = str(SaveSystem.settings.get("player_name", "سجين"))
	visible = true
