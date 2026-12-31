extends Control
## Main menu (Arabic). Builds the whole UI in code.

var _guide_panel: Control
var _settings_panel: SettingsPanel
var _continue_btn: Button
var _new_btn: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	SaveSystem.load_all()
	NetworkManager.game_start_requested.connect(_on_game_start)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AudioManager.play_music("menu")
	AudioManager.play_ambience("night_wind")
	_build()


func _build() -> void:
	# Real CC0 night panorama (Poly Haven) behind the Arabic menu, with a dark
	# shade so the gold and white text stays readable.
	var bg_tex: Texture2D = AssetLibrary.real_ui_texture("menu_bg", 1920) if AssetLibrary != null else null
	if bg_tex != null:
		var bg_img := TextureRect.new()
		bg_img.texture = bg_tex
		bg_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg_img.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg_img.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg_img)
		var shade := ColorRect.new()
		shade.color = Color(0.01, 0.02, 0.04, 0.58)
		shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(shade)
	else:
		var bg := ColorRect.new()
		bg.color = Color(0.025, 0.035, 0.055)
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(bg)

	# A subtle top glow to suggest the lighthouse on a dark horizon.
	var glow := ColorRect.new()
	glow.color = Color(0.1, 0.12, 0.16, 0.3)
	glow.anchor_left = 0.0
	glow.anchor_top = 0.0
	glow.anchor_right = 1.0
	glow.anchor_bottom = 0.22
	add_child(glow)

	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 60
	root.offset_right = -60
	root.offset_top = 36
	root.offset_bottom = -30
	root.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_theme_constant_override("separation", 12)
	add_child(root)

	var title := Label.new()
	title.text = "ساعة الصفر: جزيرة الإعدام"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 58)
	title.add_theme_color_override("font_color", Color(0.95, 0.82, 0.42))
	root.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "ZERO HOUR: EXECUTION ISLAND — لعبة هروب وتعاون ثلاثية الأبعاد لأربعة لاعبين"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 22)
	subtitle.add_theme_color_override("font_color", Color(0.75, 0.82, 0.9))
	root.add_child(subtitle)

	var hd_label := Label.new()
	hd_label.text = AssetLibrary.summary() if AssetLibrary != null else ""
	hd_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hd_label.add_theme_font_size_override("font_size", 16)
	hd_label.add_theme_color_override("font_color", Color(0.55, 0.72, 0.68))
	root.add_child(hd_label)

	var credits := Label.new()
	credits.text = "مجسمات وخامات وصور حقيقية برخصة CC0 — Poly Haven و KayKit (Kay Lousberg)"
	credits.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	credits.add_theme_font_size_override("font_size", 15)
	credits.add_theme_color_override("font_color", Color(0.62, 0.68, 0.74))
	root.add_child(credits)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 18)
	root.add_child(spacer)

	var buttons := VBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	buttons.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	root.add_child(buttons)

	if SaveSystem.has_campaign():
		var day_saved := int(SaveSystem.campaign.get("day", 1))
		_continue_btn = _menu_button("متابعة الحملة الفردية — اليوم %d" % day_saved)
		_continue_btn.pressed.connect(_on_continue)
		buttons.add_child(_continue_btn)

	_new_btn = _menu_button("بدء الحملة الفردية (٧ أيام)")
	_new_btn.pressed.connect(_on_new_solo)
	buttons.add_child(_new_btn)

	var mp_btn := _menu_button("اللعب الجماعي المحلي (LAN)")
	mp_btn.pressed.connect(_on_multiplayer)
	buttons.add_child(mp_btn)

	var settings_btn := _menu_button("الإعدادات")
	settings_btn.pressed.connect(_on_settings)
	buttons.add_child(settings_btn)

	var guide_btn := _menu_button("دليل اللعبة")
	guide_btn.pressed.connect(_on_guide)
	buttons.add_child(guide_btn)

	var quit_btn := _menu_button("خروج")
	quit_btn.pressed.connect(_on_quit)
	buttons.add_child(quit_btn)

	var footer := Label.new()
	footer.text = "الإصدار 1.1.0 — أربعة سجناء. سبعة أيام. قارب واحد. الهروب من جزيرة الإعدام."
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_theme_font_size_override("font_size", 18)
	footer.add_theme_color_override("font_color", Color(0.6, 0.66, 0.74))
	root.add_child(footer)

	_settings_panel = SettingsPanel.new()
	add_child(_settings_panel)

	_build_guide()


func _menu_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(560, 66)
	b.add_theme_font_size_override("font_size", 26)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.14, 0.2, 0.92)
	style.border_color = Color(0.85, 0.75, 0.4, 0.5)
	style.set_border_width_all(1)
	style.set_corner_radius_all(14)
	b.add_theme_stylebox_override("normal", style)
	var hover := style.duplicate()
	hover.bg_color = Color(0.16, 0.22, 0.31, 0.95)
	hover.border_color = Color(0.95, 0.82, 0.42, 0.9)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", hover)
	return b


func _build_guide() -> void:
	_guide_panel = Control.new()
	_guide_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_guide_panel.visible = false
	add_child(_guide_panel)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_guide_panel.add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -470
	panel.offset_right = 470
	panel.offset_top = -300
	panel.offset_bottom = 300
	_guide_panel.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	var title := Label.new()
	title.text = "دليل اللعبة"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(0.95, 0.82, 0.42))
	box.add_child(title)

	var text := Label.new()
	text.text = "أنت وأصدقاؤكم أربعة سجناء محكوم عليهم بالإعدام داخل سجن عسكري على جزيرة معزولة.\n\n" \
		+ "• الأيام من 1 إلى 6 مدتها 10 دقائق لكل يوم: استكشف، اجمع المعلومات، ابحث عن عناصر الهروب.\n" \
		+ "• اليوم السابع مدته 15 دقيقة: ثبّت العناصر، اصعد القارب، وأوصل الفريق إلى البر قرب المنارة.\n" \
		+ "• إذا فشلتم في يوم، يعيد المضيف ذلك اليوم فقط دون فقدان تقدم الأيام السابقة.\n" \
		+ "• عناصر الهروب أربعة: مقص حديد، جالون وقود، مجاديف وسترات نجاة، مفتاح القارب.\n" \
		+ "• الحراس يرون بالضوضاء والضوء والحركة. انحنِ لتقل الضوضاء، واختبئ في الظلام.\n" \
		+ "• إذا أُمسك بك حارس تصبح مصاباً؛ يستطيع زميلك إنقاذك بالاقتراب والضغط على «تفاعل».\n" \
		+ "• أدوار القارب: السائق، الملاح، الفني، مسؤول الإنقاذ. الفردي يتحكم بكل الأدوار.\n\n" \
		+ "التحكم باللمس: العصا اليسرى للحركة، اسحب على يمين الشاشة للنظر، والأزرار للقفز والركض والانحناء والتفاعل.\n" \
		+ "على الكمبيوتر: WASD للحركة، الفأرة للنظر، E تفاعل، F استخدام، G إسقاط، Shift ركض، Ctrl انحناء، Space قفز."
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_theme_font_size_override("font_size", 20)
	text.add_theme_color_override("font_color", Color(0.88, 0.92, 0.96))
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(text)

	var close := Button.new()
	close.text = "إغلاق"
	close.custom_minimum_size = Vector2(200, 56)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.add_theme_font_size_override("font_size", 22)
	close.pressed.connect(func(): _guide_panel.visible = false)
	box.add_child(close)


func _on_continue() -> void:
	AudioManager.play("click")
	var data := SaveSystem.load_campaign()
	GameState.load_persistent(data)
	NetworkManager.start_solo()


func _on_new_solo() -> void:
	AudioManager.play("click")
	GameState.new_campaign()
	NetworkManager.start_solo()


func _on_multiplayer() -> void:
	AudioManager.play("click")
	get_tree().change_scene_to_file("res://scenes/lobby/lobby.tscn")


func _on_settings() -> void:
	AudioManager.play("click")
	_settings_panel.open()


func _on_guide() -> void:
	AudioManager.play("click")
	_guide_panel.visible = true


func _on_quit() -> void:
	get_tree().quit()


func _on_game_start(_seed_value: int) -> void:
	get_tree().change_scene_to_file("res://scenes/game/game_world.tscn")
