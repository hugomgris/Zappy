extends Node

const ResourceCtrl = preload("res://scenes/world/resources/ResourceController.gd")

var _failed: bool = false

func _quit(code: int) -> void:
	get_tree().quit.call_deferred(code)

func _assert(cond: bool, msg: String) -> void:
	if _failed:
		return
	if not cond:
		_failed = true
		push_error("[FAIL] " + msg)
		print("[FAIL] " + msg)
		_quit(1)

func _ready() -> void:
	var res_scene: PackedScene = preload("res://scenes/world/resources/deraumere.tscn")
	var res: Area3D = res_scene.instantiate()
	if res.get_script() != ResourceCtrl:
		res.set_script(ResourceCtrl)
	add_child(res)

	# 1. Baseline at q=1 (and safe at q=0)
	var s0: float = res.compute_target_scale(0.0)
	var s1: float = res.compute_target_scale(1.0)
	var s2: float = res.compute_target_scale(2.0)
	var s5: float = res.compute_target_scale(5.0)
	var s20: float = res.compute_target_scale(20.0)
	var s21: float = res.compute_target_scale(21.0)
	var s500: float = res.compute_target_scale(500.0)

	_assert(is_equal_approx(s0, res.min_scale), "q=0 must clamp to min_scale")
	_assert(is_equal_approx(s1, res.min_scale), "q=1 must equal min_scale")

	# 2. Monotonic growth & diminishing returns
	_assert(s2 > s1 and s5 > s2 and s20 > s5 and s500 >= s20, "scale must grow monotonically")
	_assert((s2 - s1) > (s21 - s20), "curve must show diminishing returns")

	# 3. Hard ceiling at extreme quantities (never dwarfs 0.5-unit player)
	_assert(s500 <= res.max_scale + 0.0001, "extreme quantity must not exceed max_scale")
	_assert(res.compute_target_y_offset(500.0) <= res.max_y_lift + 0.0001, "y lift must clamp to max_y_lift")

	# 4. Initial placement snaps immediately; subsequent updates step smoothly at 12 fps
	res.transform_by_quantity(1.0)
	_assert(is_equal_approx(res.scale.x, res.min_scale), "initial transform_by_quantity should snap")

	res.transform_by_quantity(20.0)
	_assert(is_equal_approx(res.scale.x, res.min_scale), "subsequent update should not snap before next tick")
	res._process(1.0 / res.animation_fps)
	_assert(res.scale.x > res.min_scale and res.scale.x < s20, "single 12-fps tick should step smoothly toward target")

	for _i in range(30):
		res._process(1.0 / res.animation_fps)
	_assert(abs(res.scale.x - s20) < 0.01, "scale should converge to target")

	if _failed:
		return
	print("[PASS] test_resource_scaling: all assertions passed")
	_quit(0)
