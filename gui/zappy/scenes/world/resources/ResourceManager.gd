# Manages the resources in relation to tiles and their contents
extends Node3D

@onready var world_root: Node3D = %WorldRoot

const SCENES: Dictionary = {
	"nourriture": preload("res://scenes/world/resources/nourriture.tscn"),
	"linemate": preload("res://scenes/world/resources/linemate.tscn"),
	"deraumere": preload("res://scenes/world/resources/deraumere.tscn"),
	"sibur": preload("res://scenes/world/resources/sibur.tscn"),
	"mendiane": preload("res://scenes/world/resources/mendiane.tscn"),
	"phiras": preload("res://scenes/world/resources/phiras.tscn"),
	"thystame": preload("res://scenes/world/resources/thystame.tscn"),
}

var _riso_3d_shader: Shader = preload("res://addons/riso_v2/riso_v2_3d.gdshader")
var _resource_mats: Dictionary = {} # String -> ShaderMaterial
var _highlighted_resource: String = ""
const RESOURCE_COVERAGES: Dictionary = {
	"nourriture": Vector2(0.0,  0.70), # Medium Blue
	"linemate":   Vector2(0.35, 0.75), # Light Purple Overprint
	"deraumere":  Vector2(0.75, 0.75), # Rich Speckled Overprint
	"sibur":      Vector2(0.0,  0.45), # Soft Blue Halftone
	"mendiane":   Vector2(1.0,  0.0),  # Solid Pink
	"phiras":     Vector2(0.90, 0.35), # Warm Berry Overprint
	"thystame":   Vector2(1.0,  1.0),  # Solid Deep Indigo
}

func _ready() -> void:
	GameData.world_initialized.connect(_place_initial_resources)
	CommandProcessor.resource_placed.connect(_on_resource_placed)
	CommandProcessor.resource_taken.connect(_on_resource_taken)
	CommandProcessor.tile_updated.connect(_on_tile_updated)

func _place_initial_resources() -> void:
	for pos in GameData.tiles:
		var tile_data: GameData.TileState = GameData.tiles[pos]
		_on_tile_updated(tile_data.pos, tile_data.resources)

func _place_resource(pos: Vector2i, resource: String, quantity: int) -> void:
	var tile: TileController = world_root.get_tile(pos)
	if not tile:
		push_error("ResourceManager: Tile not found at pos ", pos)
		return

	var slot: int = tile.get_free_resource_slot()
	if slot == -1:
		push_error("ResourceManager: Tile full when attempting to place ", resource)
		return

	var scene: Area3D = SCENES[resource].instantiate()
	_apply_riso_material(scene, _get_resource_material(resource))
	scene.name = resource
	scene.set_meta("resource_type", resource)
	scene.set_meta("grid_pos", pos)
	tile.occupy_resource_slot(slot, scene)
	scene.transform_by_quantity(quantity)
	if not _highlighted_resource.is_empty() and resource.to_lower() == _highlighted_resource and scene.has_method("set_highlight_scale"):
		scene.set_highlight_scale(1.85)

func _on_resource_placed(pos: Vector2i, resource: String, reserve: int) -> void:
	var tile: TileController = world_root.get_tile(pos)
	if not tile:
		push_error("ResourceManager: Tile not found at pos ", pos)
		return

	var resource_scene: Area3D = tile.get_resource_scene_from_name(resource)
	if resource_scene:
		resource_scene.transform_by_quantity(reserve)
	else:
		_place_resource(pos, resource, reserve)

func _on_resource_taken(pos: Vector2i, resource: String, reserve: int) -> void:
	var tile: TileController = world_root.get_tile(pos)
	if not tile:
		push_error("ResourceManager: Tile not found at pos ", pos)
		return

	var resource_scene: Area3D = tile.get_resource_scene_from_name(resource)
	if not resource_scene:
		return

	if reserve > 0:
		resource_scene.transform_by_quantity(reserve)
	else:
		tile.free_resource_slot(tile.get_resource_scene_index(resource))

func _on_tile_updated(pos: Vector2i, resources: Dictionary) -> void:
	var tile: TileController = world_root.get_tile(pos)
	if not tile:
		return

	for resource in GameConfig.RESOURCE_NAMES:
		var qty: int = int(resources.get(resource, 0))
		var existing: Area3D = tile.get_resource_scene_from_name(resource)
		if qty > 0:
			if existing != null:
				existing.transform_by_quantity(qty)
			else:
				_place_resource(pos, resource, qty)
		else:
			if existing != null:
				tile.free_resource_slot(tile.get_resource_scene_index(resource))

func _get_resource_material(resource: String) -> ShaderMaterial:
	if not _resource_mats.has(resource):
		var cov: Vector2 = RESOURCE_COVERAGES.get(resource, Vector2(0.0, 1.0))
		var m := ShaderMaterial.new()
		m.shader = _riso_3d_shader
		m.set_shader_parameter("ink0_coverage", cov.x)
		m.set_shader_parameter("ink1_coverage", cov.y)
		m.set_shader_parameter("shading_strength", 1.0)
		m.set_shader_parameter("shadow_density_boost", 0.60)
		m.set_shader_parameter("highlight_lift", 0.32)
		m.set_shader_parameter("shadow_overprint", Vector3(0.24, 0.24, 0.0))
		_resource_mats[resource] = m
	return _resource_mats[resource]

func _apply_riso_material(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		node.material_override = mat
	for child in node.get_children():
		_apply_riso_material(child, mat)

func _restore_resource_mat(resource: String) -> void:
	if not _resource_mats.has(resource):
		return
	var m: ShaderMaterial = _resource_mats[resource]
	var cov: Vector2 = RESOURCE_COVERAGES.get(resource, Vector2(0.0, 1.0))
	m.set_shader_parameter("ink0_coverage", cov.x)
	m.set_shader_parameter("ink1_coverage", cov.y)
	m.set_shader_parameter("ink2_coverage", 0.0)
	m.set_shader_parameter("shading_strength", 1.0)
	m.set_shader_parameter("shadow_density_boost", 0.60)
	m.set_shader_parameter("highlight_lift", 0.32)

func set_highlight(target_resource: String, active: bool) -> void:
	_highlighted_resource = target_resource.to_lower() if active else ""
	if not active:
		for res in _resource_mats.keys():
			_restore_resource_mat(res)
	else:
		for res in _resource_mats.keys():
			var m: ShaderMaterial = _resource_mats[res]
			var is_match := (not _highlighted_resource.is_empty() and str(res).to_lower() == _highlighted_resource)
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

	for pos in GameData.tiles.keys():
		var tile: TileController = world_root.get_tile(pos)
		if not tile:
			continue
		for res in GameConfig.RESOURCE_NAMES:
			var scene: Area3D = tile.get_resource_scene_from_name(res)
			if scene and scene.has_method("set_highlight_scale"):
				var mult := 1.85 if (active and not _highlighted_resource.is_empty() and res.to_lower() == _highlighted_resource) else 1.0
				scene.set_highlight_scale(mult)
