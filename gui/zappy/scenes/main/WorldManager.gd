# World general manager script.
# Owns all tile instances
extends Node3D

@export var debugMode: bool = false

const TILE_SCENE: PackedScene = preload("res://scenes/world/tiles/Tile.tscn")

var _tiles: Dictionary = {} # Vector2i -> TileController
var _built_once: bool = false

var _riso_3d_shader: Shader = preload("res://addons/riso_v2/riso_v2_3d.gdshader")
var _mat_tile_light: ShaderMaterial
var _mat_tile_dark: ShaderMaterial
var _mat_tile_light_dim: ShaderMaterial
var _mat_tile_dark_dim: ShaderMaterial

func _ready() -> void:
	_mat_tile_light     = _make_riso_mat(0.14, 0.0, 0.56, Vector3(0.0, 0.0, 0.0))
	_mat_tile_dark      = _make_riso_mat(0.55, 0.0, 1.0,  Vector3(0.0, 0.48, 0.0))
	_mat_tile_light_dim = _make_riso_mat(0.05, 0.0, 0.20, Vector3.ZERO)
	_mat_tile_dark_dim  = _make_riso_mat(0.18, 0.0, 0.30, Vector3.ZERO)
	GameData.world_initialized.connect(_on_world_initialized)
	if not GameData.map_size == Vector2i.ZERO and not GameData.tiles.is_empty():
		_on_world_initialized()

func _on_world_initialized() -> void:
	print("[WM] world_initialized received — map_size=", GameData.map_size, " tiles=", GameData.tiles.size())
	if _built_once:
		return
	_built_once = true
	_build_map()

func _build_map() -> void:
	for child in get_children():
		child.queue_free()
	_tiles.clear()

	var spacing: float = GameConfig.TILE_SIZE + GameConfig.TILE_GAP

	for x in GameData.map_size.x:
		for y in GameData.map_size.y:
			var pos := Vector2i(x, y)
			var is_dark: bool = ((pos.x + pos.y) % 2) == 1
			var tile: Area3D = TILE_SCENE.instantiate()
			_apply_riso_material(tile, _mat_tile_dark if is_dark else _mat_tile_light)
			tile.position = Vector3(x * spacing, 0.0, y * spacing)
			tile.setup(pos)
			add_child(tile)
			_tiles[pos] = tile

			tile.hovered.connect(_on_tile_hovered)
			tile.unhovered.connect(_on_tile_unhovered)

## Returns tile scene from sent position value X-Y
func get_tile(pos: Vector2i) -> TileController:
	return _tiles.get(pos)

func world_pos(grid: Vector2i) -> Vector3:
	var spacing: float = GameConfig.TILE_SIZE + GameConfig.TILE_GAP
	return Vector3(grid.x * spacing, 0.0, grid.y * spacing)

func _on_tile_hovered(pos: Vector2i) -> void:
	TooltipManager.show_tile(pos)

func _on_tile_unhovered(_pos: Vector2i) -> void:
	TooltipManager.hide_all()

func _make_riso_mat(cov0: float, cov1: float, shadow_boost: float = 0.56, shadow_overprint: Vector3 = Vector3.ZERO) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _riso_3d_shader
	m.set_shader_parameter("ink0_coverage", cov0)
	m.set_shader_parameter("ink1_coverage", cov1)
	m.set_shader_parameter("shading_strength", 1.0)
	m.set_shader_parameter("shadow_density_boost", shadow_boost)
	m.set_shader_parameter("highlight_lift", 0.0)
	m.set_shader_parameter("shadow_overprint", shadow_overprint)
	return m

func _apply_riso_material(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		node.material_override = mat
	for child in node.get_children():
		_apply_riso_material(child, mat)

func _apply_tile_only_material(node: Node, mat: Material) -> void:
	if node.name == "PlayerSlots" or node.name == "ResourceSlots":
		return
	if node is MeshInstance3D:
		node.material_override = mat
	for child in node.get_children():
		_apply_tile_only_material(child, mat)

func set_board_dimmed(dimmed: bool) -> void:
	for pos in _tiles.keys():
		var tile: Area3D = _tiles[pos]
		var is_dark: bool = ((pos.x + pos.y) % 2) == 1
		var mat: ShaderMaterial
		if dimmed:
			mat = _mat_tile_dark_dim if is_dark else _mat_tile_light_dim
		else:
			mat = _mat_tile_dark if is_dark else _mat_tile_light
		_apply_tile_only_material(tile, mat)
