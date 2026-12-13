# Tile manager script.
# Adds scenes to tile markers
# Tracks occupied slots safely even when >9 players stack on a light tile
class_name TileController

extends Area3D

@onready var collision_shape_3d: CollisionShape3D = $CollisionShape3D

var grid_pos: Vector2i
var _resource_slots: Array[Marker3D] = []
var _player_slots: Array[Marker3D] = []
var _resource_slot_occupied: Array[bool] = []
var _player_slot_occupied: Array[bool] = []

signal hovered(pos: Vector2i)
signal unhovered(pos: Vector2i)

func _ready() -> void:
	mouse_entered.connect(func(): hovered.emit(grid_pos))
	mouse_exited.connect(func(): unhovered.emit(grid_pos))

	_resource_slots = _collect_markers("ResourceSlots")
	_player_slots = _collect_markers("PlayerSlots")

	_resource_slot_occupied.resize(_resource_slots.size())
	_resource_slot_occupied.fill(false)

	_player_slot_occupied.resize(_player_slots.size())
	_player_slot_occupied.fill(false)

func setup(pos: Vector2i) -> void:
	grid_pos = pos

func get_free_resource_slot() -> int:
	return _resource_slot_occupied.find(false)

func occupy_resource_slot(index: int, scene: Area3D) -> void:
	if index < 0 or index >= _resource_slots.size():
		return
	_resource_slot_occupied[index] = true
	_resource_slots[index].add_child(scene)

func free_resource_slot(index: int) -> void:
	if index < 0 or index >= _resource_slots.size():
		return
	_resource_slot_occupied[index] = false
	if _resource_slots[index].get_child_count() == 0:
		return
	var scene: Area3D = _resource_slots[index].get_child(0)
	_resource_slots[index].remove_child(scene)
	scene.queue_free()

func get_free_player_slot() -> int:
	if _player_slots.is_empty():
		return -1
	var free_idx: int = _player_slot_occupied.find(false)
	if free_idx != -1:
		return free_idx
	var best_idx: int = 0
	var best_count: int = _player_slots[0].get_child_count()
	for i in range(1, _player_slots.size()):
		var c: int = _player_slots[i].get_child_count()
		if c < best_count:
			best_count = c
			best_idx = i
	return best_idx

func occupy_player_slot(index: int, scene: Area3D) -> void:
	if index < 0 or index >= _player_slots.size():
		return
	_player_slot_occupied[index] = true
	_player_slots[index].add_child(scene)
	scene.position = Vector3.ZERO

func free_player_slot(index: int) -> void:
	if index < 0 or index >= _player_slots.size():
		return
	if _player_slots[index].get_child_count() == 0:
		_player_slot_occupied[index] = false
		return
	var scene: Area3D = _player_slots[index].get_child(0)
	_player_slots[index].remove_child(scene)
	_player_slot_occupied[index] = _player_slots[index].get_child_count() > 0

func detach_player_scene(id: int) -> Area3D:
	for i in range(_player_slots.size()):
		for child in _player_slots[i].get_children():
			if child is Area3D and child.has_method("get_player_id") and child.get_player_id() == id:
				_player_slots[i].remove_child(child)
				_player_slot_occupied[i] = _player_slots[i].get_child_count() > 0
				return child
	return null

func _collect_markers(parent_name: String) -> Array[Marker3D]:
	var result: Array[Marker3D] = []
	var parent: Node = get_node_or_null(parent_name)
	if not parent:
		return result
	for child in parent.get_children():
		if child is Marker3D:
			result.append(child)
	return result

func get_player_marker_from_slot(slot: int) -> Marker3D:
	return _player_slots[slot]

func get_player_scene_from_id(id: int) -> Area3D:
	for i in range(_player_slots.size()):
		for child in _player_slots[i].get_children():
			if child is Area3D and child.has_method("get_player_id") and child.get_player_id() == id:
				return child
	return null

func find_player_occupied_index_from_player_id(id: int) -> int:
	for i in range(_player_slots.size()):
		for child in _player_slots[i].get_children():
			if child is Area3D and child.has_method("get_player_id") and child.get_player_id() == id:
				return i
	return -1

func get_resource_scene_from_name(resource_name: String) -> Area3D:
	for i in range(_resource_slots.size()):
		if _resource_slots[i].get_child_count() > 0:
			var target_scene: Area3D = _resource_slots[i].get_child(0)
			if target_scene.name == resource_name:
				return target_scene
	return null

func get_resource_scene_index(resource_name: String) -> int:
	for i in range(_resource_slots.size()):
		if _resource_slots[i].get_child_count() > 0:
			var target_scene: Area3D = _resource_slots[i].get_child(0)
			if target_scene.name == resource_name:
				return i
	return -1

func get_occupied_player_slots_amount() -> int:
	var count: int = 0
	for i in range(_player_slots.size()):
		count += _player_slots[i].get_child_count()
	return count
