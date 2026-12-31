extends Control
## LAN lobby: host a room or join by IP, see players and ready states.
## The host starts the game for all players.

var _connect_panel: PanelContainer
var _room_panel: PanelContainer
var _name_edit: LineEdit
var _ip_edit: LineEdit
var _port_edit: LineEdit
var _error_label: Label
var _room_info: Label
var _players_label: Label
var _ready_btn: Button
var _start_btn: Button
var _status_label: Label
var _ready_local: bool = false
var _joining: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	SaveSystem.load_all()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	NetworkManager.lobby_updated.connect(_refresh)
	NetworkManager.connection_failed.connect(_on_failed)
	NetworkManager.connected_to_server.connect(_on_connected)
	NetworkManager.server_closed.connect(_on_server_closed)
	NetworkManager.game_start_requested.connect(_on_game_start)
	_build()
	_refresh()


func _build() -> void:
	# Real CC0 coastal dawn panorama (Poly Haven) as the loading/lobby backdrop.
	var bg_tex: Texture2D = AssetLibrary.real_ui_texture("loading_bg", 1920) if AssetLibrary != null else null
	if bg_tex != null:
		var bg_img := TextureRect.new()
		bg_img.texture = bg_tex
		bg_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg_img.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg_img.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg_img)
		var shade := ColorRect.new()
		shade.color = Color(0.01, 0.02, 0.04, 0.52)
		shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(shade)
	else:
		var bg := ColorRect.new()
		bg.color = Color(0.03, 0.04, 0.06)
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(bg)

	var title := Label.new()
	title.text = "اللعب الجماعي المحلي (LAN)"
	title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title.offset_left = -400
	title.offset_right = 400
	title.offset_top = 24
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color(0.95, 0.82, 0.42))
	add_child(title)

	# --- Connection panel ---
	_connect_panel = PanelContainer.new()
	_connect_panel.set_anchors_preset(Control.PRESET_CENTER)
	_connect_panel.offset_left = -400
	_connect_panel.offset_right = 400
	_connect_panel.offset_top = -210
	_connect_panel.offset_bottom = 260
	_connect_panel.add_theme_stylebox_override("panel", _panel_style())
	add_child(_connect_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_connect_panel.add_child(box)

	var note := Label.new()
	note.text = "أربعة لاعبين كحد أقصى على نفس شبكة الواي فاي. المضيف هو صاحب الغرفة."
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 19)
	note.add_theme_color_override("font_color", Color(0.78, 0.84, 0.9))
	box.add_child(note)

	_name_edit = LineEdit.new()
	_name_edit.text = str(SaveSystem.settings.get("player_name", "سجين"))
	_name_edit.placeholder_text = "اسم اللاعب"
	box.add_child(_row("اسم اللاعب", _name_edit))

	_ip_edit = LineEdit.new()
	_ip_edit.text = "127.0.0.1"
	_ip_edit.placeholder_text = "مثال: 192.168.1.20"
	box.add_child(_row("عنوان IP للمضيف", _ip_edit))

	_port_edit = LineEdit.new()
	_port_edit.text = str(NetworkManager.DEFAULT_PORT)
	_box_edit(_port_edit)
	box.add_child(_row("المنفذ", _port_edit))

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 20)
	box.add_child(btn_row)
	var host_btn := _button("إنشاء غرفة (مضيف)")
	host_btn.pressed.connect(_on_host)
	btn_row.add_child(host_btn)
	var join_btn := _button("الانضمام إلى غرفة")
	join_btn.pressed.connect(_on_join)
	btn_row.add_child(join_btn)

	_error_label = Label.new()
	_error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_label.add_theme_font_size_override("font_size", 19)
	_error_label.add_theme_color_override("font_color", Color(0.95, 0.45, 0.4))
	box.add_child(_error_label)

	var back_btn := _button("العودة إلى القائمة الرئيسية")
	back_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back_btn.pressed.connect(_on_back)
	box.add_child(back_btn)

	# --- Room panel ---
	_room_panel = PanelContainer.new()
	_room_panel.set_anchors_preset(Control.PRESET_CENTER)
	_room_panel.offset_left = -420
	_room_panel.offset_right = 420
	_room_panel.offset_top = -230
	_room_panel.offset_bottom = 260
	_room_panel.add_theme_stylebox_override("panel", _panel_style())
	_room_panel.visible = false
	add_child(_room_panel)

	var rbox := VBoxContainer.new()
	rbox.add_theme_constant_override("separation", 14)
	_room_panel.add_child(rbox)

	_room_info = Label.new()
	_room_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_room_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_room_info.add_theme_font_size_override("font_size", 22)
	_room_info.add_theme_color_override("font_color", Color(0.95, 0.85, 0.55))
	rbox.add_child(_room_info)

	_players_label = Label.new()
	_players_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_players_label.add_theme_font_size_override("font_size", 23)
	_players_label.add_theme_color_override("font_color", Color(0.88, 0.93, 0.97))
	rbox.add_child(_players_label)

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 20)
	_status_label.add_theme_color_override("font_color", Color(0.78, 0.84, 0.9))
	rbox.add_child(_status_label)

	var controls := HBoxContainer.new()
	controls.alignment = BoxContainer.ALIGNMENT_CENTER
	controls.add_theme_constant_override("separation", 18)
	rbox.add_child(controls)

	_ready_btn = _button("أنا جاهز")
	_ready_btn.pressed.connect(_on_ready_pressed)
	controls.add_child(_ready_btn)

	_start_btn = _button("ابدأ اللعبة")
	_start_btn.pressed.connect(_on_start_pressed)
	controls.add_child(_start_btn)

	var leave_btn := _button("مغادرة الغرفة")
	leave_btn.pressed.connect(_on_leave_pressed)
	controls.add_child(leave_btn)

	_error_label = _make_error_label()


func _make_error_label() -> Label:
	return _error_label


func _box_edit(edit: LineEdit) -> void:
	edit.custom_minimum_size = Vector2(260, 48)
	edit.add_theme_font_size_override("font_size", 22)


func _row(label_text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	var l := Label.new()
	l.text = label_text
	l.custom_minimum_size = Vector2(260, 0)
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", Color(0.85, 0.9, 0.95))
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


func _panel_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.07, 0.09, 0.13, 0.96)
	s.border_color = Color(0.8, 0.72, 0.45, 0.55)
	s.set_border_width_all(2)
	s.set_corner_radius_all(14)
	s.set_content_margin_all(24)
	return s


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(240, 60)
	b.add_theme_font_size_override("font_size", 23)
	return b


func _get_player_name() -> String:
	var n := _name_edit.text.strip_edges()
	if n == "":
		n = "سجين"
	SaveSystem.settings["player_name"] = n
	SaveSystem.save_all()
	return n


func _on_host() -> void:
	AudioManager.play("click")
	_error_label.text = ""
	var port := int(_port_edit.text) if _port_edit.text.is_valid_int() else NetworkManager.DEFAULT_PORT
	if NetworkManager.host_game(_get_player_name(), port):
		_ready_local = false
		_refresh()


func _on_join() -> void:
	AudioManager.play("click")
	_error_label.text = ""
	var port := int(_port_edit.text) if _port_edit.text.is_valid_int() else NetworkManager.DEFAULT_PORT
	_joining = true
	_status_label.text = "جارٍ الاتصال بالمضيف..."
	if not NetworkManager.join_game(_ip_edit.text, _get_player_name(), port):
		_joining = false


func _on_connected() -> void:
	_joining = false
	_refresh()


func _on_failed(reason: String) -> void:
	_joining = false
	_error_label.text = reason
	_refresh()


func _on_server_closed() -> void:
	_error_label.text = "أغلق المضيف الغرفة."
	_refresh()


func _on_ready_pressed() -> void:
	AudioManager.play("click")
	_ready_local = not _ready_local
	NetworkManager.set_ready(_ready_local)
	_refresh()


func _on_start_pressed() -> void:
	AudioManager.play("click")
	NetworkManager.request_start_game()


func _on_leave_pressed() -> void:
	AudioManager.play("click")
	NetworkManager.leave_game()
	_refresh()


func _on_back() -> void:
	AudioManager.play("click")
	NetworkManager.leave_game()
	get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn")


func _on_game_start(_seed_value: int) -> void:
	get_tree().change_scene_to_file("res://scenes/game/game_world.tscn")


func _refresh() -> void:
	if _connect_panel == null:
		return
	var in_room := NetworkManager.mode != NetworkManager.Mode.SOLO and (NetworkManager.players.size() > 0)
	_connect_panel.visible = not in_room
	_room_panel.visible = in_room
	if not in_room:
		if _joining:
			_error_label.text = "جارٍ الاتصال..."
		return
	var local_id := NetworkManager.local_id()
	var host_mode := NetworkManager.mode == NetworkManager.Mode.HOST
	var ip_text := "غير معروف"
	if host_mode:
		var ips: Array[String] = []
		for addr in IP.get_local_addresses():
			if addr.contains(":") or addr.begins_with("127."):
				continue
			ips.append(addr)
		ip_text = "، ".join(ips) if not ips.is_empty() else "127.0.0.1"
		_room_info.text = "اسم الغرفة: %s\nعنوان IP المحلي: %s\nالمنفذ: %d" % [NetworkManager.room_name, ip_text, NetworkManager.port]
	else:
		_room_info.text = "اسم الغرفة: %s\nالمضيف: %s:%d\nأنت زائر في الغرفة" % [NetworkManager.room_name, NetworkManager.host_ip, NetworkManager.port]

	var lines: Array[String] = []
	lines.append("اللاعبون (%d / %d):" % [NetworkManager.players.size(), NetworkManager.MAX_PLAYERS])
	var ids: Array = NetworkManager.players.keys()
	ids.sort()
	for pid in ids:
		var info: Dictionary = NetworkManager.players[pid]
		var mark := "جاهز" if bool(info.get("ready", false)) else "غير جاهز"
		var me := " (أنت)" if int(pid) == local_id else ""
		var crown := " ★ المضيف" if int(pid) == 1 else ""
		lines.append("• %s%s — %s%s" % [String(info.get("name", "سجين")), me, mark, crown])
	_players_label.text = "\n".join(lines)

	_ready_btn.text = "إلغاء الجاهزية" if _ready_local else "أنا جاهز"
	_start_btn.visible = host_mode
	var all_ready := true
	for pid in NetworkManager.players:
		if int(pid) != 1 and not bool(NetworkManager.players[pid].get("ready", false)):
			all_ready = false
	_start_btn.disabled = not all_ready
	if host_mode:
		_status_label.text = "شارك عنوان IP والمنفذ مع أصدقائك. ابدأ اللعبة عندما يصبح الجميع جاهزين." if all_ready else "بانتظار جاهزية اللاعبين الآخرين..."
	else:
		_status_label.text = "بانتظار أن يبدأ المضيف اللعبة..."
