extends Node3D

@onready var world_root: Node3D = %WorldRoot

const FALLBACK_SCENE: PackedScene = preload("res://scenes/world/players/test_player.tscn")
const EGG_RING_SCENE: PackedScene = preload("res://assets/models/resources/egg_basic.glb")
const EGG_ANIM_FPS := 12.0
const EGG_RING_COUNT := 5

var _players: Dictionary = {}      # int -> Area3D
var _move_tweens: Dictionary = {}  # int -> Tween
var _rot_tweens: Dictionary = {}   # int -> Tween
var _team_slots: Dictionary = {}   # String (team_name) -> int (0..5)
var _mascot_scenes: Dictionary = {} # String (mascot_id) -> PackedScene

var _riso_3d_shader: Shader = preload("res://addons/riso_v2/riso_v2_3d.gdshader")
var _team_mats: Dictionary = {} # String -> ShaderMaterial
var _eggs: Dictionary = {}      # int (egg_id) -> Dictionary { "root": Node3D, "rings": Array[Node3D], "phase": float }
var _egg_anim_accum: float = 0.0
var _egg_time: float = 0.0
var _world_ready: bool = false
var _star_burst_shader: Shader = null
var _burst_stars: Array[Dictionary] = []
var _active_incantations: Dictionary = {} # Vector2i -> Dictionary { "pos": Vector3, "age": float, "emit_accum": float, "angle": float }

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
	CommandProcessor.egg_laid.connect(_on_egg_laid)
	CommandProcessor.egg_hatched.connect(_on_egg_hatched)
	CommandProcessor.egg_died.connect(_on_egg_died)
	CommandProcessor.incantatation_started.connect(_on_incantation_started)
	CommandProcessor.incantation_ended.connect(_on_incantation_ended)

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
	_world_ready = false
	for id in GameData.players:
		_spawn_player(int(id))
	for egg_id in GameData.eggs:
		var ed: GameData.EggData = GameData.eggs[egg_id]
		if ed != null:
			_on_egg_laid(int(egg_id), ed.pos)
	_world_ready = true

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
	if _world_ready:
		_spawn_star_burst_3d(scene.global_position + Vector3(0.0, 0.55, 0.0), 12, 1.0)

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

# -----------------------------------------------------------------------------
# FORKING / EGG AUDIOVISUAL PIPELINE (5-ring 12 FPS upward treadmill)
# -----------------------------------------------------------------------------
var _egg_mat: ShaderMaterial = null

func _get_egg_material() -> ShaderMaterial:
	if _egg_mat == null:
		_egg_mat = ShaderMaterial.new()
		_egg_mat.shader = _riso_3d_shader
		# High-contrast Ink 0 + Ink 2 accent so eggs pop off Ink 1 checkerboard tiles
		_egg_mat.set_shader_parameter("ink0_coverage", 0.92)
		_egg_mat.set_shader_parameter("ink1_coverage", 0.0)
		_egg_mat.set_shader_parameter("ink2_coverage", 0.85)
		_egg_mat.set_shader_parameter("shading_strength", 1.0)
		_egg_mat.set_shader_parameter("shadow_density_boost", 0.55)
		_egg_mat.set_shader_parameter("highlight_lift", 0.35)
		_egg_mat.set_shader_parameter("shadow_overprint", Vector3(0.30, 0.25, 0.0))
		_egg_mat.set_shader_parameter("shade_steps", 3)
	return _egg_mat

func _on_egg_laid(egg_id: int, tile_pos: Vector2i) -> void:
	if _eggs.has(egg_id):
		return
	var tile: TileController = world_root.get_tile(tile_pos)
	if not tile:
		return

	var mat := _get_egg_material()
	var root := Node3D.new()
	root.name = "Egg_%d" % egg_id

	# Slight radial offset if multiple eggs sit on the same tile
	var same_tile_count := 0
	for e in _eggs.values():
		if e.get("tile_pos") == tile_pos and e.get("state") == "active":
			same_tile_count += 1
	var off := Vector3.ZERO
	if same_tile_count > 0:
		var ang := float(same_tile_count) * 2.1
		off = Vector3(cos(ang) * 0.28, 0.0, sin(ang) * 0.28)
	add_child(root)
	root.global_position = tile.global_position + Vector3(off.x, 1.04, off.z)

	var rings: Array[Node3D] = []
	for i in range(EGG_RING_COUNT):
		var ring := EGG_RING_SCENE.instantiate() as Node3D
		_apply_riso_material(ring, mat)
		root.add_child(ring)
		rings.append(ring)

	var entry := {
		"root": root,
		"rings": rings,
		"tile_pos": tile_pos,
		"phase": randf(),
		"state": "spawning",
		"state_t": 0.0,
	}
	_eggs[egg_id] = entry
	_update_egg_rings(entry, _egg_time)

func _begin_egg_exit(egg_id: int) -> void:
	if not _eggs.has(egg_id):
		return
	var entry: Dictionary = _eggs[egg_id]
	if entry.get("state") == "exiting":
		return
	entry["state"] = "exiting"
	entry["state_t"] = 0.0

func _on_egg_hatched(egg_id: int) -> void:
	if not _eggs.has(egg_id):
		return
	var entry: Dictionary = _eggs[egg_id]
	entry["hatched"] = true

func _on_egg_died(egg_id: int) -> void:
	_begin_egg_exit(egg_id)

func _update_egg_rings(entry: Dictionary, t: float) -> void:
	var root: Node3D = entry["root"]
	if not is_instance_valid(root):
		return
	var rings: Array = entry["rings"]
	var phase: float = float(entry["phase"])
	var state: String = str(entry.get("state", "active"))
	var st: float = float(entry.get("state_t", 0.0))

	var climb_speed := 0.55 if entry.get("hatched", false) else 0.32
	var max_height := 1.15

	if state == "spawning":
		var spawn_s := lerpf(0.25, 1.0, minf(st / 0.25, 1.0))
		root.scale = Vector3(spawn_s, spawn_s, spawn_s)
	elif state == "exiting":
		# Expansive upward surge: exaggerate climb & flare outward before vanishing
		var u_exit := clampf(st / 0.34, 0.0, 1.0)
		var flare := lerpf(1.0, 1.38, u_exit)
		root.scale = Vector3(flare, lerpf(1.0, 1.25, u_exit), flare)
		for i in range(rings.size()):
			var ring: Node3D = rings[i]
			if not is_instance_valid(ring):
				continue
			var base_u := fposmod((float(i) / float(rings.size())) + t * climb_speed + phase, 1.0)
			var surge_u := base_u + u_exit * 1.15
			ring.position.y = surge_u * max_height
			var s := lerpf(1.0, 0.14, minf(surge_u, 1.0)) * (1.0 - u_exit * 0.75)
			ring.scale = Vector3(s, s, s)
			ring.visible = (surge_u < 1.22) and (s > 0.04)
		return
	else:
		root.scale = Vector3.ONE

	for i in range(rings.size()):
		var ring: Node3D = rings[i]
		if not is_instance_valid(ring):
			continue
		var u := fposmod((float(i) / float(rings.size())) + t * climb_speed + phase, 1.0)
		ring.position.y = u * max_height
		var s := lerpf(1.0, 0.14, u)
		if u < 0.08:
			s *= u / 0.08
		elif u > 0.90:
			s *= maxf(0.0, (1.0 - u) / 0.10)
		ring.scale = Vector3(s, s, s)
		ring.visible = s > 0.02

func _process(delta: float) -> void:
	if _eggs.is_empty() and _burst_stars.is_empty() and _active_incantations.is_empty():
		return
	_egg_anim_accum += delta
	var step := 1.0 / EGG_ANIM_FPS
	if _egg_anim_accum < step:
		return
	_egg_anim_accum = fmod(_egg_anim_accum, step)
	_egg_time += step

	var to_remove: Array[int] = []
	for egg_id in _eggs.keys():
		var entry: Dictionary = _eggs[egg_id]
		var state: String = str(entry.get("state", "active"))
		if state == "spawning":
			entry["state_t"] = float(entry["state_t"]) + step
			if float(entry["state_t"]) >= 0.25:
				entry["state"] = "active"
		elif state == "exiting":
			entry["state_t"] = float(entry["state_t"]) + step
			if float(entry["state_t"]) >= 0.34:
				to_remove.append(int(egg_id))
				continue
		_update_egg_rings(entry, _egg_time)

	for eid in to_remove:
		var entry: Dictionary = _eggs[eid]
		_eggs.erase(eid)
		var root: Node3D = entry["root"]
		if is_instance_valid(root):
			root.queue_free()

	_step_incantation_sparkles(step)
	_step_burst_stars(step)

# -----------------------------------------------------------------------------
# LOCALIZED 12 FPS RISO STAR & SPARK FIREWORKS (egg hatch & new player spawn)
# -----------------------------------------------------------------------------
const STAR_BURST_3D_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

uniform vec3 star_cov = vec3(0.0, 0.0, 0.95);
uniform int star_kind = 0;

vec3 srgb_to_linear(vec3 c) {
	if (OUTPUT_IS_SRGB) { return c; }
	vec3 lo = c / 12.92;
	vec3 hi = pow((c + 0.055) / 1.055, vec3(2.4));
	return mix(lo, hi, greaterThanEqual(c, vec3(0.04045)));
}

void vertex() {
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0],
		INV_VIEW_MATRIX[1],
		INV_VIEW_MATRIX[2],
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(sx, 0.0, 0.0, 0.0),
		vec4(0.0, sy, 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0)
	);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	bool keep = false;
	if (star_kind == 0) {
		vec2 q = abs(p);
		keep = (pow(q.x, 0.60) + pow(q.y, 0.60)) < 1.0;
	} else if (star_kind == 1) {
		keep = (abs(p.x) < 0.16 && abs(p.y) < 0.92) || (abs(p.y) < 0.16 && abs(p.x) < 0.92);
	} else if (star_kind == 2) {
		keep = length(p) < 0.72;
	} else {
		bool card = (abs(p.x) < 0.14 && abs(p.y) < 0.96) || (abs(p.y) < 0.14 && abs(p.x) < 0.96);
		vec2 r45 = vec2(p.x - p.y, p.x + p.y) * 0.70710678;
		bool diag = (abs(r45.x) < 0.12 && abs(r45.y) < 0.62) || (abs(r45.y) < 0.12 && abs(r45.x) < 0.62);
		keep = card || diag || (length(p) < 0.26);
	}
	if (!keep) {
		discard;
	}
	ALBEDO = srgb_to_linear(star_cov);
}
"""

func _spawn_star_burst_3d(world_pos: Vector3, count: int = 12, burst_scale: float = 1.0) -> void:
	if _star_burst_shader == null:
		_star_burst_shader = Shader.new()
		_star_burst_shader.code = STAR_BURST_3D_SHADER

	for i in range(count):
		var ang := (TAU * float(i) / float(count)) + randf_range(-0.25, 0.25)
		var elev := randf_range(0.45, 1.25)
		var spd := randf_range(1.4, 2.9) * burst_scale
		var vel := Vector3(cos(ang) * spd, elev * spd * 0.95, sin(ang) * spd)
		var sz := randf_range(0.24, 0.46) * burst_scale
		var kind := randi_range(0, 3)

		var cov: Vector3
		match i % 3:
			0: cov = Vector3(0.0, 0.0, 0.95)   # Bright Ink 2 sparkle
			1: cov = Vector3(0.95, 0.0, 0.55)  # Warm Ink 0 + Ink 2
			_: cov = Vector3(0.85, 0.85, 0.0)  # Deep overprint accent

		var mat := ShaderMaterial.new()
		mat.shader = _star_burst_shader
		mat.set_shader_parameter("star_cov", cov)
		mat.set_shader_parameter("star_kind", kind)

		var quad := QuadMesh.new()
		quad.size = Vector2(sz, sz)
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		mi.global_position = world_pos

		_burst_stars.append({
			"node": mi,
			"vel": vel,
			"life": 0.0,
			"max_life": randf_range(0.55, 0.90),
		})

func _step_burst_stars(dt: float) -> void:
	for i in range(_burst_stars.size() - 1, -1, -1):
		var b: Dictionary = _burst_stars[i]
		var n: MeshInstance3D = b["node"]
		if not is_instance_valid(n):
			_burst_stars.remove_at(i)
			continue
		b["life"] = float(b["life"]) + dt
		var t: float = float(b["life"]) / float(b["max_life"])
		if t >= 1.0:
			n.queue_free()
			_burst_stars.remove_at(i)
			continue
		var vel: Vector3 = b["vel"]
		vel.y -= float(b.get("gravity", 4.2)) * dt
		vel *= float(b.get("drag", 0.92))
		b["vel"] = vel
		n.global_position += vel * dt
		var s := clampf(1.0 - t * 0.85, 0.12, 1.0)
		n.scale = Vector3(s, s, s)

# -----------------------------------------------------------------------------
# INCANTATION SPARKLES (ongoing helix) & SUCCESS FIREWORKS (tall 2-tier crown)
# -----------------------------------------------------------------------------
func _on_incantation_started(tile_pos: Vector2i, _level: int, _player_ids: Array[int]) -> void:
	var tile: TileController = world_root.get_tile(tile_pos)
	if not tile:
		return
	_active_incantations[tile_pos] = {
		"pos": tile.global_position + Vector3(0.0, 1.05, 0.0),
		"age": 0.0,
		"emit_accum": 0.0,
		"angle": randf() * TAU,
	}

func _on_incantation_ended(tile_pos: Vector2i, success: bool) -> void:
	var world_pos := Vector3.ZERO
	if _active_incantations.has(tile_pos):
		world_pos = _active_incantations[tile_pos]["pos"]
		_active_incantations.erase(tile_pos)
	else:
		var tile: TileController = world_root.get_tile(tile_pos)
		if tile:
			world_pos = tile.global_position + Vector3(0.0, 1.05, 0.0)
	if success and world_pos != Vector3.ZERO:
		_spawn_incantation_fireworks_3d(world_pos + Vector3(0.0, 0.4, 0.0))

func _ensure_star_burst_shader() -> void:
	if _star_burst_shader == null:
		_star_burst_shader = Shader.new()
		_star_burst_shader.code = STAR_BURST_3D_SHADER

func _step_incantation_sparkles(dt: float) -> void:
	if _active_incantations.is_empty():
		return
	_ensure_star_burst_shader()
	var expired: Array[Vector2i] = []
	for tpos in _active_incantations.keys():
		var inc: Dictionary = _active_incantations[tpos]
		inc["age"] = float(inc["age"]) + dt
		inc["angle"] = float(inc["angle"]) + dt * 5.2
		if float(inc["age"]) > 18.0:
			expired.append(tpos)
			continue
		# Spawn 2 counter-orbiting tiny sparkles every 12 FPS tick
		var base_pos: Vector3 = inc["pos"]
		var ang: float = float(inc["angle"])
		for arm in range(2):
			var a := ang + float(arm) * PI
			var rad := randf_range(0.55, 0.82)
			var spawn_p := base_pos + Vector3(cos(a) * rad, randf_range(0.0, 0.25), sin(a) * rad)
			var vel := Vector3(-sin(a) * 0.55, randf_range(1.15, 1.75), cos(a) * 0.55)
			var cov := Vector3(0.0, 0.72, 0.92) if arm == 0 else Vector3(0.0, 0.0, 0.98)
			var kind := 0 if arm == 0 else 1
			var sz := randf_range(0.16, 0.28)
			_spawn_single_star_3d(spawn_p, vel, sz, kind, cov, randf_range(0.42, 0.68), -0.4, 0.96)
	for tpos in expired:
		_active_incantations.erase(tpos)

func _spawn_incantation_fireworks_3d(world_pos: Vector3) -> void:
	_ensure_star_burst_shader()
	# Tier 1: High-arcing 8-point starburst crown
	var crown_count := 14
	for i in range(crown_count):
		var ang := (TAU * float(i) / float(crown_count)) + randf_range(-0.14, 0.14)
		var spd := randf_range(1.6, 2.6)
		var vel := Vector3(cos(ang) * spd, randf_range(3.8, 5.2), sin(ang) * spd)
		var cov: Vector3
		match i % 3:
			0: cov = Vector3(0.0, 0.0, 1.0)    # Pure Ink 2 gold
			1: cov = Vector3(0.95, 0.0, 0.35)  # Bright Ink 0 coral/pink
			_: cov = Vector3(0.0, 0.85, 0.85)  # Vivid Ink 1 + Ink 2
		_spawn_single_star_3d(world_pos, vel, randf_range(0.34, 0.56), 3, cov, randf_range(0.85, 1.25), 5.6, 0.94)

	# Tier 2: Inner glittering ring of 4-point stars
	var ring_count := 10
	for i in range(ring_count):
		var ang := (TAU * float(i) / float(ring_count)) + 0.31
		var spd := randf_range(2.4, 3.4)
		var vel := Vector3(cos(ang) * spd, randf_range(2.0, 3.0), sin(ang) * spd)
		var cov := Vector3(0.0, 0.0, 0.95) if (i % 2 == 0) else Vector3(0.85, 0.85, 0.0)
		_spawn_single_star_3d(world_pos + Vector3(0.0, 0.25, 0.0), vel, randf_range(0.22, 0.38), 0, cov, randf_range(0.65, 0.95), 4.8, 0.93)

func _spawn_single_star_3d(
	world_pos: Vector3,
	vel: Vector3,
	sz: float,
	kind: int,
	cov: Vector3,
	max_life: float,
	gravity: float,
	drag: float
) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = _star_burst_shader
	mat.set_shader_parameter("star_cov", cov)
	mat.set_shader_parameter("star_kind", kind)

	var quad := QuadMesh.new()
	quad.size = Vector2(sz, sz)
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_position = world_pos

	_burst_stars.append({
		"node": mi,
		"vel": vel,
		"life": 0.0,
		"max_life": max_life,
		"gravity": gravity,
		"drag": drag,
	})
