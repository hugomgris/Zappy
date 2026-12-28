extends Control

const SWATCH_SHADER: Shader = preload("res://addons/riso_v2/riso_v2_swatch.gdshader")

const RISO_INK_SWATCHES: Array[Color] = [
	Color("#FF48B0"), Color("#EE2272"), Color("#F5256A"), Color("#B81D4E"), Color("#F23018"), Color("#FF6C4F"), Color("#EE5C00"),
	Color("#FF9933"), Color("#FFB511"), Color("#FFE800"), Color("#C8E619"), Color("#6EF2CE"), Color("#00A8B8"), Color("#0092D6"),
	Color("#007AF0"), Color("#5218CC"), Color("#7B2CBF"), Color("#00994D"), Color("#007358"), Color("#1F4E5F"), Color("#1C1B22"),
]

const RISO_PAPER_SWATCHES: Array[Color] = [
	Color("#F4F5F2"), # Cool Rag
	Color("#DFC9A6"), # Warm Kraft
	Color("#F2DCE0"), # Rose Tint
	Color("#D4DDD6"), # Vintage Sage
]

var active_slot: int = 0
var _boil_strength: float = 0.0
var _center: CenterContainer
var _grid: GridContainer
var _swatch_mats: Array[ShaderMaterial] = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

	_center = CenterContainer.new()
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_center)

	_grid = GridContainer.new()
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center.add_child(_grid)

	ColorManager.palette_changed.connect(func(_p: Dictionary): _rebuild_swatches())
	ColorManager.ink_shimmer_changed.connect(_on_shimmer_changed)
	_rebuild_swatches()

func _on_shimmer_changed(val: float) -> void:
	_boil_strength = clampf(val, 0.0, 1.0)
	for m in _swatch_mats:
		if m:
			m.set_shader_parameter("boil_strength", _boil_strength)

func set_active_slot(slot_idx: int) -> void:
	if active_slot == slot_idx:
		return
	active_slot = slot_idx
	_rebuild_swatches()

func show_for_tray(tray_screen_rect: Rect2) -> void:
	visible = true
	_center.position = tray_screen_rect.position + Vector2(6.0, 6.0)
	_center.size = tray_screen_rect.size - Vector2(12.0, 12.0)

func hide_drawer() -> void:
	visible = false

func _rebuild_swatches() -> void:
	if not _grid:
		return
	_swatch_mats.clear()
	for child in _grid.get_children():
		child.queue_free()

	var is_paper := (active_slot == 3)
	_grid.columns = 2 if is_paper else 7
	_grid.add_theme_constant_override("h_separation", 8 if is_paper else 6)
	_grid.add_theme_constant_override("v_separation", 8 if is_paper else 6)

	var colors := RISO_PAPER_SWATCHES if is_paper else RISO_INK_SWATCHES
	var swatch_sz := Vector2(106, 40) if is_paper else Vector2(26, 26)
	var cur_pal := ColorManager.get_palette()
	var cur_col: Color = cur_pal.get("paper" if is_paper else "ink%d" % active_slot, Color.WHITE)
	var active_paper: Color = cur_pal.get("paper", Color(0.93, 0.91, 0.88))

	# Overprint dark border tint derived from active ink0 + ink1 so framing matches the active palette
	var i0: Color = cur_pal.get("ink0", Color("#EE2272"))
	var i1: Color = cur_pal.get("ink1", Color("#00A8B8"))
	var overprint_border := Color(i0.r * i1.r * 0.65, i0.g * i1.g * 0.65, i0.b * i1.b * 0.65, 1.0)

	for idx in range(colors.size()):
		var c: Color = colors[idx]
		var selected := c.is_equal_approx(cur_col)

		var btn := Button.new()
		btn.custom_minimum_size = swatch_sz
		btn.focus_mode = Control.FOCUS_NONE

		var mat := ShaderMaterial.new()
		mat.shader = SWATCH_SHADER
		mat.set_shader_parameter("swatch_color", c)
		mat.set_shader_parameter("sheet_paper", active_paper)
		mat.set_shader_parameter("border_ink", overprint_border)
		mat.set_shader_parameter("is_paper_swatch", is_paper)
		mat.set_shader_parameter("is_selected", selected)
		mat.set_shader_parameter("button_size_px", swatch_sz)
		mat.set_shader_parameter("boil_strength", _boil_strength)
		mat.set_shader_parameter("seed_offset", float(idx) * 3.7)
		btn.material = mat
		_swatch_mats.append(mat)

		var sb := StyleBoxFlat.new()
		sb.bg_color = Color.WHITE
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sb)
		btn.add_theme_stylebox_override("pressed", sb)

		btn.mouse_entered.connect(func():
			mat.set_shader_parameter("ink_coverage", 0.96)
			SoundManager.play_ui_hover()
		)
		btn.mouse_exited.connect(func(): mat.set_shader_parameter("ink_coverage", 0.86))

		var picked := c
		btn.pressed.connect(func():
			SoundManager.play_ui_click()
			_apply_swatch(picked)
		)
		_grid.add_child(btn)

func _apply_swatch(c: Color) -> void:
	if active_slot == 3:
		ColorManager.set_paper_color(c)
	else:
		ColorManager.set_ink_color(active_slot, c)
	_rebuild_swatches()
