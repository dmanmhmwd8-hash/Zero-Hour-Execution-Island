class_name Stamina
extends RefCounted
## Stamina: local sprint reserve. Sprinting drains it, then a short pause
## is needed before it regenerates. Heavy items drain it faster.

const MAX_VALUE: float = 100.0
const SPRINT_DRAIN: float = 13.0
const REGEN_RATE: float = 17.0
const REGEN_DELAY: float = 1.1
## A small reserve is required before a new sprint can start (stops rapid toggling).
const MIN_TO_START: float = 10.0

var value: float = MAX_VALUE
var _delay: float = 0.0


func reset() -> void:
	value = MAX_VALUE
	_delay = 0.0


func ratio() -> float:
	return clampf(value / MAX_VALUE, 0.0, 1.0)


func can_sprint() -> bool:
	return value > MIN_TO_START


func is_empty() -> bool:
	return value <= 0.0


## Advance the reserve. `active` is true while the player is actually sprinting.
## `load_factor` grows with the weight of the carried item (1.0 = empty hands).
func tick(delta: float, active: bool, load_factor: float = 1.0) -> void:
	if delta <= 0.0:
		return
	if active and value > 0.0:
		value = maxf(0.0, value - SPRINT_DRAIN * maxf(0.5, load_factor) * delta)
		_delay = REGEN_DELAY
	else:
		_delay = maxf(0.0, _delay - delta)
		if _delay <= 0.0:
			value = minf(MAX_VALUE, value + REGEN_RATE * delta)
