extends Node

const TIME_STEPS := 10
const MIN_TIME_UNIT := 1
const MAX_TIME_UNIT := 100
const MIN_INTERVAL := 0.07  # fastest tick
const MAX_INTERVAL := 1.0   # slowest tick

signal time_value_changed(value: int)   # the server time unit t (1..100): bigger = faster game

# Real seconds between two commands of the MOCK server for a given time unit t.
# In the real game a command takes 7/t seconds (avance = 7 time units), so t=100 gives 0.07 s
# and t=1 would give 7 s; the result is clamped to the playable tick range
# [MIN_INTERVAL, MAX_INTERVAL]. Bigger t -> SHORTER interval (faster game).
# (The slider used to feed t itself to the mock as "seconds", so any step above the minimum
# made each mock command take 10..100 s and the game looked frozen.)
func interval_for(time_unit: int) -> float:
	return clampf(7.0 / float(maxi(time_unit, 1)), MIN_INTERVAL, MAX_INTERVAL)

func set_time_value(step: int) -> void:
	step = clamp(step, 0, TIME_STEPS)
	var t := float(step) / float(TIME_STEPS)
	var time_unit := int(round(lerp(float(MIN_TIME_UNIT), float(MAX_TIME_UNIT), t)))
	print("TIME STEP IS NOW ", step, " -> time_unit=", time_unit)
	time_value_changed.emit(time_unit)
