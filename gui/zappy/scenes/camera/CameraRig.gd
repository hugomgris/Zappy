# Axonometric camera manager (set up + controller)
extends Node3D

signal follow_interrupted()

@onready var _pitch: Node3D = %Pitch
@onready var _zoom_arm: Node3D = %ZoomArm
@onready var _camera: Camera3D = %Camera

@export var move_speed: float = 0.85          # fraction of camera.size per second
@export var fast_pan_multiplier: float = 2.0  # Shift+WASD speed boost
@export var zoom_factor: float = 0.85         # multiplicative step per wheel notch
@export var min_zoom_size: float = 3.0
@export var follow_zoom_size: float = 6.0        # close-up inspection floor
@export var lerp_speed: float = 10.0
@export var yaw_lerp_speed: float = 5.0       # preserves 12-fps stepped rotation frames
@export var pitch_angle_deg: float = 60.0
@export var initial_yaw_deg: float = 45.0
@export var margin_offset: float = 1.5
@export var bounds_margin_tiles: float = 2.0

@export var animation_fps: float = 12.0

var _anim_accum: float = 0.0
var _initial_camera_size: float = 10.0

var _pos_target: Vector3 = Vector3.ZERO
var _pitch_target: float = -60.0
var _size_target: float = 10.0
var _yaw_target: float = 0.0
var _bounds: Rect2 = Rect2()
var _initialized: bool = false
var _follow_active: bool = false

var _grid_center: Vector3 = Vector3.ZERO

func _ready() -> void:
	_pitch_target = -pitch_angle_deg
	_pitch.rotation_degrees.x = _pitch_target
	_yaw_target = deg_to_rad(initial_yaw_deg)
	rotation.y = _yaw_target
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL

func initialize_for_map(size: Vector2i) -> void:
	var spacing: float = GameConfig.TILE_SIZE + GameConfig.TILE_GAP
	var grid_center := Vector3(
		(size.x - 1) * spacing * 0.5,
		0.0,
		(size.y - 1) * spacing * 0.5
	)
	var span: float = max(size.x, size.y) * spacing

	_initial_camera_size = max(min_zoom_size, span * margin_offset)
	_size_target = _initial_camera_size
	_camera.size = _size_target
	_grid_center = grid_center

	_pitch_target = -pitch_angle_deg
	_pitch.rotation_degrees.x = _pitch_target
	_yaw_target = deg_to_rad(initial_yaw_deg)
	rotation.y = _yaw_target

	_camera.position.z = span * 2.0

	var half_w: float = size.x * spacing * 0.5
	var half_h: float = size.y * spacing * 0.5
	var pad: float = bounds_margin_tiles * spacing
	_bounds = Rect2(
		grid_center.x - half_w - pad,
		grid_center.z - half_h - pad,
		(half_w + pad) * 2.0,
		(half_h + pad) * 2.0
	)

	_pos_target = _clamp_to_bounds(_grid_center)
	position = _pos_target
	_initialized = true

func _process(delta: float) -> void:
	if not _initialized:
		return

	_handle_keyboard(delta)

	_anim_accum += delta
	var anim_step := 1.0 / animation_fps
	if _anim_accum >= anim_step:
		_anim_accum = fmod(_anim_accum, anim_step)
		step_lerp(anim_step)

func _unhandled_input(event: InputEvent) -> void:
	if not _initialized:
		return

	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_at_screen_pos(event.position, true)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_at_screen_pos(event.position, false)

	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_MIDDLE):
		if Input.is_action_pressed("shift") or Input.is_key_pressed(KEY_SHIFT):
			drag_pitch(event.relative.y)
		else:
			drag_pan(event.relative)

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_R:
			reset_view()

func _handle_keyboard(delta: float) -> void:
	var dir := _get_pan_input_vector()
	if dir != Vector2.ZERO:
		var fast: bool = Input.is_action_pressed("shift") or Input.is_key_pressed(KEY_SHIFT)
		pan_by_input(dir, delta, fast)

	if Input.is_action_just_pressed("rotate_left"):
		rotate_step(-1)

	if Input.is_action_just_pressed("rotate_right"):
		rotate_step(1)

func _get_pan_input_vector() -> Vector2:
	var dir := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	var wasd := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	)
	var combined := dir + wasd
	return combined.normalized() if combined.length() > 1.0 else combined

func pan_by_input(dir: Vector2, delta: float, fast: bool = false) -> void:
	if dir == Vector2.ZERO or delta <= 0.0:
		return
	if _follow_active:
		_follow_active = false
		follow_interrupted.emit()
	var world_dir := Vector3(dir.x, 0.0, dir.y).rotated(Vector3.UP, rotation.y)
	var mult: float = fast_pan_multiplier if fast else 1.0
	var speed: float = _camera.size * move_speed * mult
	_pos_target = _clamp_to_bounds(_pos_target + world_dir * speed * delta)

func drag_pan(relative_px: Vector2) -> void:
	if _follow_active:
		_follow_active = false
		follow_interrupted.emit()
	var vp := get_viewport()
	var vp_h: float = float(vp.get_visible_rect().size.y) if vp else 810.0
	vp_h = max(vp_h, 1.0)
	var units_per_px: float = _camera.size / vp_h
	var sin_pitch: float = max(abs(sin(deg_to_rad(_pitch.rotation_degrees.x))), 0.2)
	var local_delta := Vector3(
		-relative_px.x * units_per_px,
		0.0,
		(-relative_px.y * units_per_px) / sin_pitch
	)
	_pos_target = _clamp_to_bounds(_pos_target + local_delta.rotated(Vector3.UP, rotation.y))

func drag_pitch(relative_y_px: float) -> void:
	_pitch_target = clamp(_pitch_target - relative_y_px * 0.25, -80.0, -20.0)

func zoom_at_screen_pos(screen_pos: Vector2, zoom_in: bool) -> void:
	var old_size: float = _size_target
	var factor: float = zoom_factor if zoom_in else (1.0 / zoom_factor)
	var new_size: float = clamp(old_size * factor, min_zoom_size, _initial_camera_size)
	if is_equal_approx(new_size, old_size):
		return

	var ratio: float = new_size / old_size
	if not _follow_active:
		var hit := _screen_to_ground(screen_pos)
		if hit.is_finite():
			var shift := (hit - _pos_target) * (1.0 - ratio)
			shift.y = 0.0
			_pos_target = _clamp_to_bounds(_pos_target + shift)

	_size_target = new_size

func rotate_step(step_dir: int) -> void:
	_yaw_target += float(signi(step_dir)) * PI * 0.5

func reset_view() -> void:
	if _follow_active:
		_follow_active = false
		follow_interrupted.emit()
	_pos_target = _clamp_to_bounds(_grid_center)
	_size_target = _initial_camera_size
	_pitch_target = -pitch_angle_deg
	_yaw_target = deg_to_rad(initial_yaw_deg)

func focus_on(world_pos: Vector3) -> void:
	_pos_target = _clamp_to_bounds(Vector3(world_pos.x, 0.0, world_pos.z))

func step_lerp(delta: float) -> void:
	var t: float = clamp(lerp_speed * delta, 0.0, 1.0)
	var yaw_t: float = clamp(yaw_lerp_speed * delta, 0.0, 1.0)
	_pos_target = _clamp_to_bounds(_pos_target)
	position = position.lerp(_pos_target, t)
	_pitch.rotation_degrees.x = lerpf(_pitch.rotation_degrees.x, _pitch_target, t)
	rotation.y = lerp_angle(rotation.y, _yaw_target, yaw_t)
	_camera.size = lerpf(_camera.size, _size_target, t)

func _clamp_to_bounds(pos: Vector3) -> Vector3:
	if _bounds.size == Vector2.ZERO:
		return Vector3(pos.x, 0.0, pos.z)
	return Vector3(
		clamp(pos.x, _bounds.position.x, _bounds.position.x + _bounds.size.x),
		0.0,
		clamp(pos.z, _bounds.position.y, _bounds.position.y + _bounds.size.y)
	)

func _screen_to_ground(screen_pos: Vector2) -> Vector3:
	if not _camera or not _camera.is_inside_tree():
		return Vector3(INF, INF, INF)
	var ray_origin := _camera.project_ray_origin(screen_pos)
	var ray_dir := _camera.project_ray_normal(screen_pos)
	if abs(ray_dir.y) < 0.0001:
		return Vector3(INF, INF, INF)
	var t := -ray_origin.y / ray_dir.y
	return ray_origin + ray_dir * t

func set_follow_active(active: bool, snap_zoom: bool = true) -> void:
	_follow_active = active
	if active and snap_zoom:
		_size_target = clampf(follow_zoom_size, min_zoom_size, _initial_camera_size)
