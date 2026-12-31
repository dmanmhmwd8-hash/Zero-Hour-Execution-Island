class_name ResultsScreen
extends CanvasLayer
## Victory screen shown when the boat reaches the lighthouse shore.

signal menu_requested

var _root: Control
var _details: Label


func _ready() -> void:
	layer = 25
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.visible = false
	add_child(_root)

	# Real CC0 sunset coast panorama (Poly Haven) behind the victory panel.
	var bg_tex: Texture2D = AssetLibrary.real_ui_texture("results_bg", 1920) if AssetLibrary != null else null
	if bg_tex != null:
		var bg_img := TextureRect.new()
		bg_img.texture = bg_tex
		bg_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg_img.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg_img.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(bg_img)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.05, 0.04, 0.5 if bg_tex != null else 0.88)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(820, 0)
	panel.position = Vector2(-410, -210)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.1, 0.09, 0.96)
	style.border_color = Color(0.85, 0.72, 0.3)
	style.set_border_width_all(2)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(30)
	panel.add_theme_stylebox_override("panel", style)
	_root.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	panel.add_child(box)

	var title := Label.new()
	title.text = "نجونا!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 56)
	title.add_theme_color_override("font_color", Color(0.95, 0.85, 0.45))
	box.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "نجح الفريق في الهروب من جزيرة الإعدام"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.add_theme_font_size_override("font_size", 26)
	box.add_child(subtitle)

	_details = Label.new()
	_details.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.add_theme_font_size_override("font_size", 19)
	_details.add_theme_color_override("font_color", Color(0.82, 0.88, 0.9))
	box.add_child(_details)

	var btn := Button.new()
	btn.text = "العودة إلى القائمة الرئيسية"
	btn.custom_minimum_size = Vector2(360, 64)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", 24)
	btn.pressed.connect(_on_menu)
	box.add_child(btn)


func show_results(details_text: String) -> void:
	_details.text = details_text
	_root.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_menu() -> void:
	AudioManager.play("click")
	menu_requested.emit()
