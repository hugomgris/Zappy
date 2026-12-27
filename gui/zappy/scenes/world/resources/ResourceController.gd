extends Area3D

@export var float_height: float = 0.05
@export var float_speed: float = 1.2
@export var animation_fps: float = 12.0

@export var min_scale: float = 1.0
@export var max_scale: float = 1.5
@export var half_saturation_qty: float = 4.0
@export var max_y_lift: float = 0.08
@export var scale_lerp_speed: float = 8.0

var _anim_accum: float = 0.0
var _base_origin: Vector3 = Vector3.ZERO
var _origin: Vector3 = Vector3.ZERO
var _target_origin_y: float = 0.0
var _target_scale: float = 1.0
var _highlight_scale_mult: float = 1.0
var _has_initial_scale: bool = false
var _time: float = 0.0

func _ready() -> void:
	_base_origin = position
	_origin = position
	_target_origin_y = position.y
	_time = randf() * TAU # de-sync rando

func _process(delta: float) -> void:
	_anim_accum += delta
	var anim_step: float = 1.0 / maxf(animation_fps, 1.0)
	if _anim_accum >= anim_step:
		_anim_accum = fmod(_anim_accum, anim_step)
		_step_animation(anim_step)

func _step_animation(step_delta: float) -> void:
	_time += step_delta * float_speed
	var t: float = clampf(scale_lerp_speed * step_delta, 0.0, 1.0)
	var next_s: float = lerpf(scale.x, _target_scale * _highlight_scale_mult, t)
	scale = Vector3.ONE * next_s
	_origin.y = lerpf(_origin.y, _target_origin_y, t)
	position = _origin + Vector3(0.0, sin(_time) * float_height, 0.0)

func compute_saturation(quantity: float) -> float:
	var excess: float = maxf(0.0, quantity - 1.0)
	var k: float = maxf(0.001, half_saturation_qty)
	return clampf(excess / (excess + k), 0.0, 1.0)

func compute_target_scale(quantity: float) -> float:
	var sat: float = compute_saturation(quantity)
	return clampf(lerpf(min_scale, max_scale, sat), min_scale, max_scale)

func compute_target_y_offset(quantity: float) -> float:
	return compute_saturation(quantity) * max_y_lift

func transform_by_quantity(quantity: float) -> void:
	_target_scale = compute_target_scale(quantity)
	_target_origin_y = _base_origin.y + compute_target_y_offset(quantity)
	if not _has_initial_scale:
		_has_initial_scale = true
		scale = Vector3.ONE * (_target_scale * _highlight_scale_mult)
		_origin.y = _target_origin_y

func set_highlight_scale(mult: float) -> void:
	_highlight_scale_mult = mult
