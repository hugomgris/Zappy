extends Node

const TIME_STEPS := 10
const MIN_TIME_UNIT := 1
const MAX_TIME_UNIT := 100
const MIN_INTERVAL := 0.07  # fastest tick
const MAX_INTERVAL := 1.0   # slowest tick

signal time_value_changed(value: int)   # the server time unit t (1..100): bigger = faster game

var current_time_unit: int = MIN_TIME_UNIT

func time_unit_for_step(step: int) -> int:
	step = clamp(step, 0, TIME_STEPS)
	var t := float(step) / float(TIME_STEPS)
	return int(round(lerp(float(MIN_TIME_UNIT), float(MAX_TIME_UNIT), t)))

# Real seconds between two commands of the MOCK server for a given time unit t.
func interval_for(time_unit: int) -> float:
	return clampf(7.0 / float(maxi(time_unit, 1)), MIN_INTERVAL, MAX_INTERVAL)

func set_time_value(step: int) -> void:
	var time_unit := time_unit_for_step(step)
	current_time_unit = time_unit
	print("TIME STEP IS NOW ", step, " -> time_unit=", time_unit)
	time_value_changed.emit(time_unit)
