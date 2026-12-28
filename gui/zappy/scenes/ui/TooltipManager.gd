extends Control

@onready var tile_tooltip: Panel = $TileTooltip
@onready var player_tooltip: Panel = $PlayerTooltip
@onready var resource_tooltip: Panel = $ResourceTooltip
@onready var egg_tooltip: Panel = $EggTooltip

const INNER_VIEWPORT_RECT := Rect2(135.0, 135.0, 810.0, 810.0)
const CLAMP_PADDING: float = 8.0
const CURSOR_OFFSET_X: float = 24.0
const ORIENTATION_NAMES := {1: "N", 2: "E", 3: "S", 4: "W"}

@export var animation_fps: float = 12.0

var _anim_accum: float = 0.0
var _active_panel: Panel = null
var _compositor_mouse := Vector2.ZERO
var _tooltips: Control = null

var _tile_title: Label
var _tile_body: Label
var _player_title: Label
var _player_body: Label
var _resource_title: Label
var _resource_body: Label

var _panel_widths: Dictionary = {}
var _panel_border_mats: Dictionary = {}
var _show_seq: int = 0

func initialize(tooltips: Control) -> void:
	_tooltips = tooltips

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_panel_layouts()
	_hide_all()
	_apply_riso_v2()

func _make_bold_font(embolden: float) -> FontVariation:
	var fv := FontVariation.new()
	fv.base_font = ThemeDB.fallback_font
	fv.variation_embolden = embolden
	return fv

func _build_panel_layouts() -> void:
	var tile_nodes := _setup_panel_layout(tile_tooltip, 240.0)
	_tile_title = tile_nodes[0]
	_tile_body = tile_nodes[1]

	var player_nodes := _setup_panel_layout(player_tooltip, 240.0)
	_player_title = player_nodes[0]
	_player_body = player_nodes[1]

	var res_nodes := _setup_panel_layout(resource_tooltip, 230.0)
	_resource_title = res_nodes[0]
	_resource_body = res_nodes[1]

	if egg_tooltip:
		egg_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _setup_panel_layout(panel: Panel, min_width: float) -> Array:
	if not panel:
		return [null, null]
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.custom_minimum_size = Vector2(min_width, 0.0)
	panel.size = Vector2(min_width, 40.0)
	_panel_widths[panel] = min_width

	for child in panel.get_children():
		child.queue_free()

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.name = "VBox"
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	var title := Label.new()
	title.name = "Title"
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var zappy_font: Font = load("res://assets/fonts/ZappyDisplay-Regular.ttf")
	title.add_theme_font_override("font", zappy_font if zappy_font else _make_bold_font(0.65))
	title.add_theme_font_size_override("font_size", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var sep := HSeparator.new()
	sep.name = "Separator"
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sep_style := StyleBoxLine.new()
	sep_style.thickness = 4
	sep.add_theme_stylebox_override("separator", sep_style)
	sep.add_theme_constant_override("separation", 4)
	vbox.add_child(sep)

	var body := Label.new()
	body.name = "Body"
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_theme_font_override("font", _make_bold_font(0.45))
	body.add_theme_font_size_override("font_size", 16)
	body.add_theme_constant_override("line_spacing", 4)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	vbox.add_child(body)

	return [title, body]

func show_tile(pos: Vector2i) -> void:
	var data := GameData.get_tile(pos)
	if not data:
		push_error("TooltipManager: show_tile failed to fetch tile data at ", pos)
		return

	_tile_title.text = "TILE (%d, %d)" % [data.pos.x, data.pos.y]
	var lines: Array[String] = []
	lines.append("Players: %d" % data.player_ids.size())
	lines.append("Eggs: %d" % data.egg_ids.size())

	var res_lines: Array[String] = []
	for r in GameConfig.RESOURCE_NAMES:
		var qty: int = int(data.resources.get(r, 0))
		if qty > 0:
			res_lines.append("%s: %d" % [r.capitalize(), qty])

	if res_lines.is_empty():
		lines.append("Resources: None")
	else:
		lines.append_array(res_lines)

	_tile_body.text = "\n".join(lines)
	_show(tile_tooltip)

func show_player(id: int) -> void:
	var data := GameData.get_player(id)
	if not data:
		return

	_player_title.text = "PLAYER #%d" % data.id
	var facing: String = ORIENTATION_NAMES.get(data.orientation, "?")
	var food: int = int(data.inventory.get("nourriture", 0))
	var stones: int = 0
	for r in GameConfig.RESOURCE_NAMES:
		if r != "nourriture":
			stones += int(data.inventory.get(r, 0))

	var lines: Array[String] = [
		"Team: %s" % data.team,
		"Level: %d / 8" % data.level,
		"Pos: (%d, %d)  [%s]" % [data.pos.x, data.pos.y, facing],
		"Food: %d" % food,
		"Stones: %d" % stones,
	]
	_player_body.text = "\n".join(lines)
	_show(player_tooltip)

func show_resource(pos: Vector2i, resource_type: String) -> void:
	var tile := GameData.get_tile(pos)
	if not tile:
		return

	var on_tile: int = int(tile.resources.get(resource_type, 0))
	var map_total: int = 0
	for t in GameData.tiles.values():
		map_total += int(t.resources.get(resource_type, 0))

	_resource_title.text = resource_type.to_upper()
	var lines: Array[String] = [
		"Tile: (%d, %d)" % [pos.x, pos.y],
		"On tile: %d" % on_tile,
		"Map total: %d" % map_total,
	]
	_resource_body.text = "\n".join(lines)
	_show(resource_tooltip)

func hide_all() -> void:
	_hide_all()

func _process(delta: float) -> void:
	if not (_active_panel and _active_panel.visible):
		_anim_accum = 0.0
		return
	_anim_accum += delta
	var anim_step: float = 1.0 / max(animation_fps, 1.0)
	if _anim_accum >= anim_step:
		_anim_accum = fmod(_anim_accum, anim_step)
		_track_cursor(_active_panel)

func _fit_panel_to_content(panel: Panel) -> void:
	var min_w: float = float(_panel_widths.get(panel, 230.0))
	var margin := panel.get_node_or_null("Margin") as MarginContainer
	var vbox := margin.get_node_or_null("VBox") as VBoxContainer if margin else null
	if not margin or not vbox:
		return

	var title := vbox.get_node_or_null("Title") as Label
	var sep := vbox.get_node_or_null("Separator") as Control
	var body := vbox.get_node_or_null("Body") as Label

	var pad_l: int = margin.get_theme_constant("margin_left")
	var pad_r: int = margin.get_theme_constant("margin_right")
	var pad_t: int = margin.get_theme_constant("margin_top")
	var pad_b: int = margin.get_theme_constant("margin_bottom")
	var inner_w: float = maxf(140.0, min_w - float(pad_l + pad_r))

	var title_h: float = 28.0
	if title:
		title.custom_minimum_size = Vector2(inner_w, 0.0)
		title_h = maxf(title.get_combined_minimum_size().y, 26.0)

	var sep_h: float = 12.0
	if sep:
		sep.custom_minimum_size = Vector2(inner_w, 12.0)
		sep_h = maxf(sep.get_combined_minimum_size().y, 12.0)

	var body_h: float = 48.0
	if body:
		body.custom_minimum_size = Vector2(inner_w, 0.0)
		var line_count: int = maxi(1, body.text.count("\n") + 1)
		var line_h: float = float(body.get_theme_font_size("font_size")) + float(body.get_theme_constant("line_spacing"))
		body_h = maxf(body.get_combined_minimum_size().y, float(line_count) * line_h + 6.0)

	var v_sep: float = float(vbox.get_theme_constant("separation")) * 2.0
	var fitted := Vector2(min_w, pad_t + pad_b + title_h + sep_h + body_h + v_sep + 8.0)

	panel.custom_minimum_size = fitted
	panel.size = fitted
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _show(panel: Panel) -> void:
	_show_seq += 1
	var seq := _show_seq
	_hide_all()
	_fit_panel_to_content(panel)
	panel.visible = true
	_active_panel = panel
	_anim_accum = 0.0
	_track_cursor(panel)
	await get_tree().process_frame
	if seq != _show_seq or _active_panel != panel or not panel.visible:
		return
	_fit_panel_to_content(panel)
	_track_cursor(panel)

func _hide_all() -> void:
	for child in get_children():
		if child is Panel:
			child.visible = false
	_active_panel = null

func compute_clamped_position(mouse_pos: Vector2, panel_size: Vector2) -> Vector2:
	var min_x: float = INNER_VIEWPORT_RECT.position.x + CLAMP_PADDING
	var min_y: float = INNER_VIEWPORT_RECT.position.y + CLAMP_PADDING
	var max_x: float = max(min_x, INNER_VIEWPORT_RECT.end.x - CLAMP_PADDING - panel_size.x)
	var max_y: float = max(min_y, INNER_VIEWPORT_RECT.end.y - CLAMP_PADDING - panel_size.y)

	var x: float = mouse_pos.x + CURSOR_OFFSET_X
	if x + panel_size.x > INNER_VIEWPORT_RECT.end.x - CLAMP_PADDING:
		x = mouse_pos.x - CURSOR_OFFSET_X - panel_size.x
	var y: float = mouse_pos.y - panel_size.y * 0.5

	return Vector2(clamp(x, min_x, max_x), clamp(y, min_y, max_y))

func _track_cursor(panel: Panel) -> void:
	panel.position = compute_clamped_position(_compositor_mouse, panel.size)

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

func _apply_riso_recursive(node: Node, mat_text: Material, mat_border: Material) -> void:
	for child in node.get_children():
		if child is RichTextLabel or child is Label:
			child.material = mat_text
		elif child is MeshInstance2D:
			child.material = mat_border
		elif child is HSeparator:
			child.material = mat_border
			var sep_style := child.get_theme_stylebox("separator") as StyleBoxLine
			if sep_style:
				sep_style.color = Color(1.0, 1.0, 1.0, 1.0)
				sep_style.thickness = 4
		_apply_riso_recursive(child, mat_text, mat_border)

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

	var mat_text := _make_riso_2d_mat(text_cov, 0)
	var mat_border := _make_riso_2d_mat(Vector3(border.r, border.g, border.b), 0)
	_panel_border_mats[panel] = mat_border
	_apply_riso_recursive(panel, mat_text, mat_border)

func _apply_riso_v2() -> void:
	var mat_direct := _make_riso_2d_mat(Vector3.ONE, 3) # DirectRGB
	var indigo := Color(0.85, 1.0, 0.0, 1.0)
	_apply_riso_panel(tile_tooltip,     Color(0.0,  0.0, 0.95, 1.0), indigo,      Vector3(0.95, 1.0, 0.0), mat_direct)
	var paper_white := Color(0.0, 0.0, 0.0, 1.0)
	_apply_riso_panel(player_tooltip,   Color(0.85, 1.0, 0.0,  1.0), paper_white, Vector3(0.0,  0.0, 0.0), mat_direct)
	_apply_riso_panel(resource_tooltip, Color(1.0,  0.0, 0.0,  1.0), indigo,      Vector3(0.0,  0.0, 0.0), mat_direct)
	_apply_riso_panel(egg_tooltip,      Color(1.0,  0.0, 0.55, 1.0), indigo,      Vector3(0.0,  0.0, 0.0), mat_direct)
