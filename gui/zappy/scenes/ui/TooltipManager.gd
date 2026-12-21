extends Control

@onready var tile_tooltip: Panel = $TileTooltip
@onready var player_tooltip: Panel = $PlayerTooltip
@onready var resource_tooltip: Panel = $ResourceTooltip
@onready var egg_tooltip: Panel = $EggTooltip

var _active_panel: Panel = null
var _compositor_mouse := Vector2.ZERO
var _tooltips: Control = null

func initialize(tooltips: Control) -> void:
	_tooltips = tooltips

func _ready() -> void:
	_hide_all()
	_apply_riso_v2()
	
func show_tile(pos: Vector2i) -> void:
	var data := GameData.get_tile(pos)
	if not data:
		push_error("TooltipManager: show_tile failed to fetch tile data at ", pos)
		return
		
	tile_tooltip.populate(data)
	_show(tile_tooltip)
	
func show_player(id: int) -> void:
	var data:= GameData.get_player(id)
	if not data:
		return
		
	#player_tooltip.populate(data)
	_show(player_tooltip)
	
func hide_all() -> void:
	_hide_all()
	
func _process(delta:float) -> void:
	if _active_panel and _active_panel.visible:
		_track_cursor(_active_panel)
		
func _show(panel: Panel) -> void:
	_hide_all()
	panel.visible = true
	_active_panel = panel
	_track_cursor(panel)

func _hide_all() -> void:
	for child in get_children():
		if child is Panel:
			child.visible = false
	_active_panel = null
	
func _track_cursor(panel: Panel) -> void:
	var pos := _compositor_mouse + Vector2(32.0, -panel.size.y / 2)
	pos.x = clamp(pos.x, 0.0, 1080.0 - panel.size.x)
	pos.y = clamp(pos.y, 0.0, 1080.0 - panel.size.y)
	panel.position = pos
	
func update_mouse_position(pos: Vector2) -> void:
	_compositor_mouse = pos

func _make_riso_2d_mat(cov: Vector3, mode: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://addons/riso_v2/riso_v2_2d.gdshader")
	m.set_shader_parameter("ink0_coverage", cov.x)
	m.set_shader_parameter("ink1_coverage", cov.y)
	m.set_shader_parameter("ink2_coverage", cov.z)
	m.set_shader_parameter("coverage_mode", mode)
	return m

func _apply_riso_panel(panel: Panel, bg: Color, border: Color, text_cov: Vector3, mat_direct: Material) -> void:
	if not panel:
		return
	panel.material = mat_direct
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(5)
	sb.set_corner_radius_all(10)
	panel.add_theme_stylebox_override("panel", sb)

	var mat_text := _make_riso_2d_mat(text_cov, 0) # Uniform overrides V1 BBCode colors
	var mat_border := _make_riso_2d_mat(Vector3(border.r, border.g, border.b), 0)
	for child in panel.get_children():
		if child is RichTextLabel or child is Label:
			child.material = mat_text
		elif child is MeshInstance2D or child is HSeparator:
			child.material = mat_border

func _apply_riso_v2() -> void:
	var mat_direct := _make_riso_2d_mat(Vector3.ONE, 3) # DirectRGB
	var indigo := Color(0.85, 1.0, 0.0, 1.0)
	_apply_riso_panel(tile_tooltip,     Color(0.12, 0.0, 0.92, 1.0), indigo, Vector3(0.85, 1.0, 0.0), mat_direct)
	_apply_riso_panel(player_tooltip,   Color(0.15, 0.95, 0.0, 1.0), indigo, Vector3(0.0,  0.0, 0.0), mat_direct)
	_apply_riso_panel(resource_tooltip, Color(1.0,  0.0, 0.55, 1.0), indigo, Vector3(0.0,  0.0, 0.0), mat_direct)
	_apply_riso_panel(egg_tooltip,      Color(1.0,  0.0, 0.55, 1.0), indigo, Vector3(0.0,  0.0, 0.0), mat_direct)
