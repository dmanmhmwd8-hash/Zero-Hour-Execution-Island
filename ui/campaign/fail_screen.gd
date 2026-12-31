class_name FailScreen
extends CanvasLayer
## Arabic retry-day screen. The host controls the retry; clients wait.

signal retry_requested

var _root: Control
var _title: Label
var _reason: Label
var _details: Label
var _retry_btn: Button
var _wait_label: Label


func _ready() -> void:
	layer = 20
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.visible = false
	add_child(_root)

	# Real CC0 storm-cloud panorama (Poly Haven) behind the failure panel.
	var bg_tex: Texture2D = AssetLibrary.real_ui_texture("fail_bg", 1920) if AssetLibrary != null else null
	if bg_tex != null:
		var bg_img := TextureRect.new()
		bg_img.texture = bg_tex
		bg_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg_img.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg_img.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(bg_img)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.03, 0.52 if bg_tex != null else 0.82)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(760, 0)
	panel.position = Vector2(-380, -240)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.09, 0.13, 0.96)
	style.border_color = Color(0.8, 0.25, 0.2)
	style.set_border_width_all(2)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", style)
	_root.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)

	_title = Label.new()
	_title.text = "انتهى اليوم"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 34)
	_title.add_theme_color_override("font_color", Color(0.95, 0.42, 0.35))
	box.add_child(_title)

	_reason = Label.new()
	_reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reason.add_theme_font_size_override("font_size", 22)
	box.add_child(_reason)

	_details = Label.new()
	_details.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.add_theme_font_size_override("font_size", 18)
	_details.add_theme_color_override("font_color", Color(0.82, 0.86, 0.9))
	box.add_child(_details)

	_retry_btn = Button.new()
	_retry_btn.text = "إعادة اليوم الحالي"
	_retry_btn.custom_minimum_size = Vector2(320, 62)
	_retry_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_retry_btn.add_theme_font_size_override("font_size", 24)
	_retry_btn.pressed.connect(_on_retry)
	box.add_child(_retry_btn)

	_wait_label = Label.new()
	_wait_label.text = "بانتظار قرار المضيف لإعادة اليوم..."
	_wait_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wait_label.add_theme_color_override("font_color", Color(0.85, 0.8, 0.5))
	box.add_child(_wait_label)


func show_fail(day_number: int, reason: String, details_text: String, is_host: bool) -> void:
	_title.text = "فشل اليوم %d" % day_number
	_reason.text = reason
	_details.text = details_text
	_retry_btn.visible = is_host
	_wait_label.visible = not is_host
	_root.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func hide_fail() -> void:
	_root.visible = false


func _on_retry() -> void:
	AudioManager.play("click")
	hide_fail()
	retry_requested.emit()
