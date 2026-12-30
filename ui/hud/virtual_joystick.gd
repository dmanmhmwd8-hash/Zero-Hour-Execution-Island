class_name VirtualJoystick
extends Control
## Virtual movement stick for touch screens. Output: x right, y down.

signal value_changed(value: Vector2)

var value: Vector2 = Vector2.ZERO
var _active_index: int = -1
var _base_radius: float = 95.0
var _knob_radius: float = 42.0
var _knob_pos: Vector2 = Vector2.ZERO
var _center: Vector2 = Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	size = Vector2(230, 230)
	_apply_scale()
	_center = size * 0.5


func _apply_scale() -> void:
	var sc := clampf(float(SaveSystem.settings.get("joystick_scale", 1.0)), 0.6, 1.6)
	_base_radius = 95.0 * sc
	_knob_radius = 42.0 * sc * 0.8
	_center = size * 0.5
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_center = size * 0.5
		if event.pressed:
			if _active_index == -1 and event.position.distance_to(_center) <= _base_radius * 1.35:
				_active_index = event.index
				_update_from_pos(event.position)
		elif event.index == _active_index:
			_reset()
	elif event is InputEventScreenDrag:
		if event.index == _active_index:
			_update_from_pos(event.position)


func _update_from_pos(pos: Vector2) -> void:
	var delta := pos - _center
	var max_len := _base_radius
	if delta.length() > max_len:
		delta = delta.normalized() * max_len
	_knob_pos = delta
	value = delta / _base_radius
	value_changed.emit(value)
	queue_redraw()


func _reset() -> void:
	_active_index = -1
	_knob_pos = Vector2.ZERO
	value = Vector2.ZERO
	value_changed.emit(value)
	queue_redraw()


func reset() -> void:
	_reset()


func _draw() -> void:
	var op := clampf(float(SaveSystem.settings.get("button_opacity", 0.85)), 0.2, 1.0)
	draw_circle(_center, _base_radius, Color(0.08, 0.1, 0.14, 0.45 * op))
	draw_arc(_center, _base_radius, 0, TAU, 48, Color(0.85, 0.9, 0.95, 0.55 * op), 3.0)
	draw_circle(_center + _knob_pos, _knob_radius, Color(0.9, 0.93, 0.97, 0.55 * op))
	draw_arc(_center + _knob_pos, _knob_radius, 0, TAU, 32, Color(1, 1, 1, 0.8 * op), 2.0)
