extends Node3D

@onready var world_root: Node3D = %WorldRoot

const SCENES: Dictionary = {
	"test": preload("res://scenes/world/players/test_player.tscn")
}

var _players: Dictionary = {}     # int -> Area3D
var _move_tweens: Dictionary = {} # int -> Tween
var _rot_tweens: Dictionary = {}  # int -> Tween

var _riso_3d_shader: Shader = preload("res://addons/riso_v2/riso_v2_3d.gdshader")
var _team_mats: Dictionary = {} # String -> ShaderMaterial
const TEAM_COVERAGES: Array[Vector2] = [
	Vector2(0.0,  1.0),  # Solid Blue
	Vector2(0.85, 1.0),  # Deep Indigo Overprint
	Vector2(0.45, 0.90), # Speckled Purple-Blue
	Vector2(1.0,  0.55), # Vibrant Magenta-Purple
]

func _ready() -> void:
	GameData.world_initialized.connect(_spawn_players)
	CommandProcessor.player_spawned.connect(_spawn_player)
	CommandProcessor.player_moved.connect(_on_player_moved)
	CommandProcessor.player_rotated.connect(_on_player_rotated)
	CommandProcessor.player_leveled_up.connect(_on_player_leveled_up)
	CommandProcessor.player_died.connect(_on_player_died)

func _spawn_players() -> void:
	for id in GameData.players:
		_spawn_player(int(id))

func _spawn_player(id: int) -> void:
	if _players.has(id):
		return
	var player_data: GameData.PlayerData = GameData.get_player(id)
	if not player_data:
		return

	var pos: Vector2i = player_data.pos
	var tile: TileController = world_root.get_tile(pos)
	if not tile:
		return

	var slot: int = tile.get_free_player_slot()
	if slot == -1:
		push_error("PlayerManager: No player slots defined on tile at ", pos)
		return

	var scene: Area3D = SCENES["test"].instantiate()
	_apply_riso_material(scene, _get_team_material(str(player_data.team)))
	scene.assign_player_id(id)
	tile.occupy_player_slot(slot, scene)
	_players[id] = scene
	_rotate_player_from_orientation(scene, player_data.orientation)

	scene.hovered.connect(_on_player_hovered)
	scene.unhovered.connect(_on_player_unhovered)

func _kill_tween(table: Dictionary, id: int) -> void:
	if table.has(id):
		var tw: Tween = table[id]
		if tw != null and tw.is_valid():
			tw.kill()
		table.erase(id)

func _step_duration(units: float) -> float:
	var sec: float = units / float(maxi(GameData.time_unit, 1))
	return clampf(sec * 0.85, 0.05, 0.3)

func _on_player_moved(id: int, from: Vector2i, to: Vector2i) -> void:
	if not _players.has(id):
		_spawn_player(id)
		return

	var scene: Area3D = _players[id]
	var from_tile: TileController = world_root.get_tile(from)
	var to_tile: TileController = world_root.get_tile(to)
	if not to_tile:
		return

	_kill_tween(_move_tweens, id)

	var start_pos: Vector3 = scene.global_position

	if from_tile != null:
		from_tile.detach_player_scene(id)
	if scene.get_parent() != null:
		scene.get_parent().remove_child(scene)

	var to_slot: int = to_tile.get_free_player_slot()
	to_tile.occupy_player_slot(to_slot, scene)
	var target_pos: Vector3 = scene.global_position
	scene.global_position = start_pos

	var duration: float = _step_duration(7.0)
	var total_frames: int = maxi(1, int(round(12.0 * duration)))
	var tween: Tween = scene.create_tween()
	_move_tweens[id] = tween

	tween.tween_method(
		func(t: float) -> void:
			var frame: int = int(t * float(total_frames))
			var q_t: float = float(frame) / float(total_frames)
			scene.global_position = start_pos.lerp(target_pos, q_t),
		0.0, 1.0, duration
	)
	tween.finished.connect(func() -> void:
		if is_instance_valid(scene):
			scene.position = Vector3.ZERO
	)

func _on_player_rotated(id: int, new_orientation: int) -> void:
	if not _players.has(id):
		return
	var player_scene: Area3D = _players[id]
	_kill_tween(_rot_tweens, id)

	var target_y: float = _calculate_rotation_radians(new_orientation)
	var delta: float = wrapf(target_y - player_scene.global_rotation.y, -PI, PI)
	var start_rotation: Vector3 = player_scene.global_rotation
	var target_rotation_vector: Vector3 = Vector3(
		start_rotation.x,
		start_rotation.y + delta,
		start_rotation.z
	)

	var duration: float = _step_duration(7.0)
	var total_frames: int = maxi(1, int(round(12.0 * duration)))
	var tween: Tween = player_scene.create_tween()
	_rot_tweens[id] = tween

	tween.tween_method(
		func(t: float) -> void:
			var frame: int = int(t * float(total_frames))
			var q_t: float = float(frame) / float(total_frames)
			player_scene.global_rotation = start_rotation.lerp(target_rotation_vector, q_t),
		0.0, 1.0, duration
	)

func _on_player_died(id: int) -> void:
	_kill_tween(_move_tweens, id)
	_kill_tween(_rot_tweens, id)
	if not _players.has(id):
		return
	var scene: Area3D = _players[id]
	_players.erase(id)
	var marker: Node = scene.get_parent()
	if marker != null and marker.get_parent() != null and marker.get_parent().get_parent() is TileController:
		var tile: TileController = marker.get_parent().get_parent() as TileController
		tile.detach_player_scene(id)
	elif marker != null:
		marker.remove_child(scene)
	scene.queue_free()

func _on_player_leveled_up(id: int, new_level: int) -> void:
	print("player ", id, " leveled up and is now level ", new_level)

func _on_player_hovered(id: int) -> void:
	TooltipManager.show_player(id)

func _on_player_unhovered(_id: int) -> void:
	TooltipManager.hide_all()

func _rotate_player_from_orientation(scene: Area3D, orientation: int) -> void:
	scene.global_rotation.y = _calculate_rotation_radians(orientation)

func _calculate_rotation_radians(orientation: int) -> float:
	match orientation:
		1: return 0.0
		2: return deg_to_rad(-90)
		3: return deg_to_rad(180)
		4: return deg_to_rad(90)
	return 0.0

func _get_team_material(team_name: String) -> ShaderMaterial:
	if not _team_mats.has(team_name):
		var idx := _team_mats.size() % TEAM_COVERAGES.size()
		var cov := TEAM_COVERAGES[idx]
		var m := ShaderMaterial.new()
		m.shader = _riso_3d_shader
		m.set_shader_parameter("ink0_coverage", cov.x)
		m.set_shader_parameter("ink1_coverage", cov.y)
		m.set_shader_parameter("shading_strength", 1.0)
		m.set_shader_parameter("shadow_density_boost", 0.55)
		m.set_shader_parameter("highlight_lift", 0.34)
		m.set_shader_parameter("shadow_overprint", Vector3(0.38, 0.0, 0.0))
		_team_mats[team_name] = m
	return _team_mats[team_name]

func _apply_riso_material(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		node.material_override = mat
	for child in node.get_children():
		_apply_riso_material(child, mat)
