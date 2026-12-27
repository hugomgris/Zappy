extends Node3D

@onready var world_root: Node3D = %WorldRoot

const FALLBACK_SCENE: PackedScene = preload("res://scenes/world/players/test_player.tscn")

var _players: Dictionary = {}      # int -> Area3D
var _move_tweens: Dictionary = {}  # int -> Tween
var _rot_tweens: Dictionary = {}   # int -> Tween
var _team_slots: Dictionary = {}   # String (team_name) -> int (0..5)
var _mascot_scenes: Dictionary = {} # String (mascot_id) -> PackedScene

var _riso_3d_shader: Shader = preload("res://addons/riso_v2/riso_v2_3d.gdshader")
var _team_mats: Dictionary = {} # String -> ShaderMaterial

# 6 distinct 3-ink Riso coverages (x = ink0, y = ink1, z = ink2) for up to 6 concurrent teams
const TEAM_COVERAGES: Array[Vector3] = [
	Vector3(0.0,  0.95, 0.0),  # 0 (Piry):  Crisp Ink 1 (Aqua / Blue)
	Vector3(0.12, 0.0,  1.0),  # 1 (Cuby):  Bright Marigold Yellow (high-value pop)
	Vector3(1.0,  0.0,  0.65), # 2 (Bally): Warm Coral-Red Overprint (Ink 0 + Ink 2)
	Vector3(0.0,  0.85, 0.95), # 3 (Octy):  Emerald / Teal Overprint (Ink 1 + Ink 2)
	Vector3(0.22, 0.65, 0.0),  # 4 (Cily):  Light Periwinkle / Sky
	Vector3(0.80, 0.95, 0.0),  # 5 (Plusy): Deep Indigo Overprint (dark anchor)
]

func _ready() -> void:
	_preload_available_mascots()
	GameData.world_initialized.connect(_spawn_players)
	CommandProcessor.player_spawned.connect(_spawn_player)
	CommandProcessor.player_moved.connect(_on_player_moved)
	CommandProcessor.player_rotated.connect(_on_player_rotated)
	CommandProcessor.player_leveled_up.connect(_on_player_leveled_up)
	CommandProcessor.player_died.connect(_on_player_died)

func _preload_available_mascots() -> void:
	for mascot in GameConfig.TEAM_MASCOTS:
		var path := "res://scenes/world/players/%s.tscn" % mascot
		if ResourceLoader.exists(path):
			var packed := ResourceLoader.load(path) as PackedScene
			if packed != null:
				_mascot_scenes[mascot] = packed

func _get_team_index(team_name: String) -> int:
	if not _team_slots.has(team_name):
		# Deterministic slot assignment: use GameData.teams order if available, else arrival order
		var idx: int = GameData.teams.keys().find(team_name)
		if idx == -1:
			idx = _team_slots.size()
		_team_slots[team_name] = idx % GameConfig.MAX_TEAMS
	return _team_slots[team_name]

func _get_scene_for_team(team_name: String) -> PackedScene:
	# Match explicit mascot team name first (e.g., team named "Cuby"), else map by team index 0..5
	var lower := team_name.to_lower()
	if _mascot_scenes.has(lower):
		return _mascot_scenes[lower]
	var idx := _get_team_index(team_name)
	var mascot_id: String = GameConfig.TEAM_MASCOTS[idx % GameConfig.TEAM_MASCOTS.size()]
	if _mascot_scenes.has(mascot_id):
		return _mascot_scenes[mascot_id]
	return FALLBACK_SCENE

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

	var team_str := str(player_data.team)
	var scene: Area3D = _get_scene_for_team(team_str).instantiate()
	_apply_riso_material(scene, _get_team_material(team_str))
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
		var idx := _get_team_index(team_name)
		var cov: Vector3 = TEAM_COVERAGES[idx % TEAM_COVERAGES.size()]
		var m := ShaderMaterial.new()
		m.shader = _riso_3d_shader
		m.set_shader_parameter("ink0_coverage", cov.x)
		m.set_shader_parameter("ink1_coverage", cov.y)
		m.set_shader_parameter("ink2_coverage", cov.z)
		m.set_shader_parameter("shading_strength", 1.0)
		m.set_shader_parameter("shadow_density_boost", 0.55)
		m.set_shader_parameter("highlight_lift", 0.44)
		m.set_shader_parameter("shadow_overprint", Vector3(0.28, 0.0, 0.0))
		m.set_shader_parameter("shade_steps", 3)
		_team_mats[team_name] = m
	return _team_mats[team_name]

func _apply_riso_material(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		node.material_override = mat
	for child in node.get_children():
		_apply_riso_material(child, mat)

func get_team_name_for_mascot(mascot_name: String) -> String:
	var lower := mascot_name.to_lower()
	for t_name in GameData.teams.keys():
		if str(t_name).to_lower() == lower:
			return str(t_name)
	var slot := GameConfig.TEAM_MASCOTS.find(lower)
	if slot == -1:
		return ""
	for t_name in GameData.teams.keys():
		if _get_team_index(str(t_name)) == slot:
			return str(t_name)
	return ""

func _restore_team_mat(team_name: String) -> void:
	if not _team_mats.has(team_name):
		return
	var m: ShaderMaterial = _team_mats[team_name]
	var idx := _get_team_index(team_name)
	var cov: Vector3 = TEAM_COVERAGES[idx % TEAM_COVERAGES.size()]
	m.set_shader_parameter("ink0_coverage", cov.x)
	m.set_shader_parameter("ink1_coverage", cov.y)
	m.set_shader_parameter("ink2_coverage", cov.z)
	m.set_shader_parameter("shading_strength", 1.0)
	m.set_shader_parameter("shadow_density_boost", 0.55)
	m.set_shader_parameter("highlight_lift", 0.44)

func set_highlight(target_mascot: String, active: bool) -> void:
	if not active:
		for t_name in _team_mats.keys():
			_restore_team_mat(t_name)
		return
	var target_team := get_team_name_for_mascot(target_mascot) if not target_mascot.is_empty() else ""
	for t_name in _team_mats.keys():
		var m: ShaderMaterial = _team_mats[t_name]
		var is_match := (not target_team.is_empty() and str(t_name) == target_team)
		if is_match:
			m.set_shader_parameter("ink0_coverage", 1.0)
			m.set_shader_parameter("ink1_coverage", 1.0)
			m.set_shader_parameter("ink2_coverage", 1.0)
			m.set_shader_parameter("shading_strength", 0.25)
			m.set_shader_parameter("shadow_density_boost", 0.20)
			m.set_shader_parameter("highlight_lift", 0.0)
		else:
			m.set_shader_parameter("ink0_coverage", 0.10)
			m.set_shader_parameter("ink1_coverage", 0.10)
			m.set_shader_parameter("ink2_coverage", 0.0)
			m.set_shader_parameter("shading_strength", 0.25)
			m.set_shader_parameter("shadow_density_boost", 0.10)
			m.set_shader_parameter("highlight_lift", 0.20)

func get_player_scene(id: int) -> Node3D:
	var s = _players.get(id)
	return s if (s != null and is_instance_valid(s)) else null

func get_leader_player_id(team_name: String = "") -> int:
	var best_id := -1
	var best_lvl := -1
	for id in GameData.players.keys():
		var pid := int(id)
		if not _players.has(pid) or not is_instance_valid(_players[pid]):
			continue
		var p: GameData.PlayerData = GameData.players[id]
		if not team_name.is_empty() and str(p.team) != team_name:
			continue
		var lvl := int(p.level)
		if lvl > best_lvl or (lvl == best_lvl and (best_id == -1 or pid < best_id)):
			best_lvl = lvl
			best_id = pid
	return best_id
