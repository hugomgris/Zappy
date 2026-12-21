extends Control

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
var _center: CenterContainer
var _grid: GridContainer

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
	_rebuild_swatches()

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

	for c in colors:
		var btn := Button.new()
		btn.custom_minimum_size = swatch_sz
		btn.focus_mode = Control.FOCUS_NONE
		var selected := c.is_equal_approx(cur_col)
		var sb := StyleBoxFlat.new()
		sb.bg_color = c
		sb.set_border_width_all(3 if selected else 1)
		sb.border_color = Color(1.0, 1.0, 1.0, 1.0) if selected else Color(0.08, 0.08, 0.10, 0.75)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sb)
		btn.add_theme_stylebox_override("pressed", sb)
		var picked := c
		btn.pressed.connect(func(): _apply_swatch(picked))
		_grid.add_child(btn)

func _apply_swatch(c: Color) -> void:
	if active_slot == 3:
		ColorManager.set_paper_color(c)
	else:
		ColorManager.set_ink_color(active_slot, c)
	_rebuild_swatches()
