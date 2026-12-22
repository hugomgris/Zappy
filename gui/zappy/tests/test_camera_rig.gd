extends Node

var _failed: bool = false

func _assert(cond: bool, msg: String) -> void:
	if _failed:
		return
	if not cond:
		_failed = true
		push_error("[FAIL] " + msg)
		print("[FAIL] " + msg)
		get_tree().quit(1)

func _ready() -> void:
	var rig_scene: PackedScene = preload("res://scenes/camera/CameraRig.tscn")
	var rig: Node3D = rig_scene.instantiate()
	add_child(rig)

	# 1. Initialization on a 30x30 map
	rig.initialize_for_map(Vector2i(30, 30))
	var initial_center: Vector3 = rig.position
	var initial_size: float = rig._size_target
	_assert(initial_size > rig.min_zoom_size, "initial camera size should exceed min_zoom_size")
	_assert(rig._bounds.has_point(Vector2(initial_center.x, initial_center.z)), "bounds must contain grid center")

	# 2. WASD / keyboard panning scales with zoom and clamps to bounds
	rig.pan_by_input(Vector2(1.0, 0.0), 0.5)
	var moved_far: float = rig._pos_target.distance_to(initial_center)
	_assert(moved_far > 0.1, "pan_by_input should move target")

	rig.reset_view()
	rig._size_target = rig.min_zoom_size
	rig._camera.size = rig.min_zoom_size
	rig.pan_by_input(Vector2(1.0, 0.0), 0.5)
	var moved_close: float = rig._pos_target.distance_to(initial_center)
	_assert(moved_close < moved_far, "pan speed must scale down when zoomed in")
	rig.reset_view()
	rig._size_target = rig.min_zoom_size
	rig._camera.size = rig.min_zoom_size
	rig.pan_by_input(Vector2(1.0, 0.0), 0.5, true)
	var moved_fast: float = rig._pos_target.distance_to(initial_center)
	_assert(is_equal_approx(moved_fast, moved_close * rig.fast_pan_multiplier),
		"Shift fast-pan should scale speed by fast_pan_multiplier")

	rig.focus_on(Vector3(99999.0, 0.0, -99999.0))
	_assert(rig._pos_target.x <= rig._bounds.position.x + rig._bounds.size.x + 0.001, "x not clamped to max bound")
	_assert(rig._pos_target.z >= rig._bounds.position.y - 0.001, "z not clamped to min bound")

	# 3. Middle-mouse drag panning & Shift+drag pitch clamping
	rig.reset_view()
	rig.step_lerp(10.0)
	rig.drag_pan(Vector2(50.0, -40.0))
	_assert(rig._pos_target.distance_to(initial_center) > 0.01, "drag_pan should move _pos_target")

	rig.drag_pitch(-10000.0)
	_assert(rig._pitch_target <= -20.0 and rig._pitch_target >= -80.0, "pitch must clamp to [-80, -20]")
	rig.drag_pitch(10000.0)
	_assert(rig._pitch_target <= -20.0 and rig._pitch_target >= -80.0, "pitch must clamp to [-80, -20]")

	# 4. Rotation preserves panned focus and takes shortest angle across +/-PI
	rig.focus_on(initial_center + Vector3(4.0, 0.0, 3.0))
	rig.step_lerp(10.0)
	var panned_pos: Vector3 = rig._pos_target
	rig.rotate_step(1)
	_assert(rig._pos_target.is_equal_approx(panned_pos), "rotate_step must NOT snap back to grid center")
	var before_turn_yaw: float = rig.rotation.y
	rig.step_lerp(1.0 / rig.animation_fps)
	var first_frame_turn: float = abs(angle_difference(before_turn_yaw, rig.rotation.y))
	_assert(first_frame_turn > 0.1 and first_frame_turn < PI * 0.5 * 0.55,
		"single rotation frame should have multiple in-betweens (<55%% of 90 deg), got %.3f rad" % first_frame_turn)
	rig.step_lerp(10.0)
	for _i in range(4):
		var before_yaw: float = rig.rotation.y
		rig.rotate_step(1)
		rig.step_lerp(0.05)
		var delta_yaw: float = abs(angle_difference(before_yaw, rig.rotation.y))
		_assert(delta_yaw < PI * 0.5, "yaw lerp should take shortest path, not spin 270 deg")

	# 5. Zoom-on-cursor shifts target toward off-center cursor & respects min/max bounds
	rig.reset_view()
	rig.step_lerp(10.0)
	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	var off_center := Vector2(vp_size.x * 0.8, vp_size.y * 0.2)
	var before_zoom_pos: Vector3 = rig._pos_target
	rig.zoom_at_screen_pos(off_center, true)
	_assert(rig._size_target < initial_size, "zoom in should shrink _size_target")
	_assert(rig._pos_target.distance_to(before_zoom_pos) > 0.01, "zoom-on-cursor should shift _pos_target toward cursor")

	for _i in range(40):
		rig.zoom_at_screen_pos(off_center, true)
	_assert(is_equal_approx(rig._size_target, rig.min_zoom_size), "zoom in must clamp at min_zoom_size")

	for _i in range(40):
		rig.zoom_at_screen_pos(off_center, false)
	_assert(is_equal_approx(rig._size_target, initial_size), "zoom out must clamp at initial size")

	# 6. reset_view restores center, zoom, and pitch
	rig.reset_view()
	rig.step_lerp(10.0)
	_assert(rig.position.is_equal_approx(initial_center), "reset_view must restore grid center")
	_assert(is_equal_approx(rig._camera.size, initial_size), "reset_view must restore initial size")
	_assert(is_equal_approx(rig._pitch.rotation_degrees.x, -rig.pitch_angle_deg), "reset_view must restore pitch")

	if _failed:
		return
	print("[PASS] test_camera_rig: all assertions passed")
	get_tree().quit(0)
