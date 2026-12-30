class_name FrameCellController

extends Area2D

signal color_slot_changed(slot_index: int)
signal tooltips_toggled(enabled: bool)
signal pause_toggled(paused: bool)
signal camera_reset_requested()
signal follow_cycle_requested()

const CELL_SIZE: int = 135

const LEADER_PULSE_SCALES: Array[float] = [1.0, 0.98, 0.96, 0.94, 0.96, 0.98]
const LEADER_PULSE_SCALES_HOVERED: Array[float] = [1.0, 0.95, 0.90, 0.85, 0.90, 0.95]
const LEADER_PULSE_FPS: float = 2.0
const LOGO_ANIMS: Array[String] = ["Z", "A", "P", "P2", "Y", "!"]
const LOGO_PULSE_SCALES: Array[float] = [1.0, 0.96, 0.92, 0.88, 0.92, 0.96]

const BORDER_WIDTH = 8.0

# Risograph V2 3-ink coverages (x = Pink, y = Blue, z = Yellow)
const RISO_2D_SHADER: Shader = preload("res://addons/riso_v2/riso_v2_2d.gdshader")
# false = opaque paper-white gutters (separated at rest + clean white margin on hover)
# true  = fully transparent gutters (Outer hidden even on hover)
const TRANSPARENT_BORDERS: bool = false
const COV_KNOCKOUT     := Vector3(0.0,  0.0, 0.0)  # Bare paper white
const COV_CELL_ODD     := Vector3(0.75, 0.80, 0.0) # Purple (Pink + Blue overprint)
const COV_CELL_EVEN    := Vector3(0.15, 0.0, 0.95) # Warm Marigold Yellow
const COV_ART_PLAYER   := Vector3(0.15, 1.0, 0.0)  # Deep Blue (+ white outlines)
const COV_ART_RESOURCE := Vector3(1.0,  0.0, 0.60) # Red-Coral (+ white outlines)
const RESOURCE_ANIMS: Array[String] = [
	"Nourriture", "Linemate", "Deraumere", "Sibur", "Mendiane", "Phiras", "Thystame"
]
const PLAYER_ANIMS: Array[String] = [
	"Piry", "Cuby", "Bally", "Octy", "Cily", "Plusy"
]
static var _riso_mats: Dictionary = {}
static var followed_team_name: String = ""

@onready var _positions: Node2D = $Positions
@onready var _animations: Node2D = $Animations
@onready var _collider: CollisionShape2D = $Collider
@onready var _odd_slider: Texture2D = preload("res://assets/textures/slider_grabber_horizontal_blue.png")

@export var is_number_cell: bool = false
@export var is_horizontal_controller: bool = false
@export var is_vertical_controller: bool = false
@export var odd: bool = true
@export var fixed_position: String = "mid_left"
@export var fixed_animation: String = "Cuby"
@export var number_sprites: Array[Texture2D] = []

var _leader_cell: Node2D = null
var _top_text: RichTextLabel = null
var _level_sprites: Dictionary = {}
var _leader_name: RichTextLabel = null

var _current_max_level: Sprite2D = null
var _leader_level_label: Label = null
var _logo_letter_label: Label = null
var _is_logo_cell: bool = false

var _selected_position: Node2D = null
var _selected_animation: AnimatedSprite2D = null
var _original_position: Vector2 = Vector2.ZERO

var _is_scaled: bool = false
var _scaled_position: Node2D = null

var _slider: HSlider = null
var _current_volume_step: int = 5
var _current_color_step: int = 0
var _current_time_step: int = 0

var _pulse_step: int = 0
var _pulse_timer: float = 0.0

const COLORS_EXTRA_H_LOCAL: float = 135.5 # +271px upward at 2x scale (aligns with Cily + Plusy)
var active_color_slot: int = 0
var _colors_ui: VBoxContainer = null
var _colors_pal_label: Label = null
var _colors_auto_btn: Button = null
var _colors_misreg_btn: Button = null
var _colors_dot_btn: Button = null
var _colors_slot_btns: Array[Button] = []
var _colors_swatch_tray: PanelContainer = null
var _colors_orig_outer_top: float = -68.0
var _colors_orig_inner_top: float = -64.5

const TIME_EXTRA_H_LOCAL: float = 203.0 # +406px upward at 2x scale (aligns with Octy + Cily + Plusy)
var _time_ui: VBoxContainer = null
var _time_speed_label: Label = null
var _time_pause_btn: Button = null
var _time_tooltips_btn: Button = null
var _time_follow_btn: Button = null

const VOLUME_EXTRA_H_LOCAL: float = 68.0 # +136px upward at 2x scale (1 cell shorter than Colors -> 5-4-3 staircase)
var _volume_ui: VBoxContainer = null
var _volume_master_label: Label = null
var _volume_mute_btn: Button = null
var _volume_layer_labels: Dictionary = {}

var _stats_ui: Control = null
var _stats_title: Label = null
var _stats_body: Label = null
var _stats_refresh_timer: float = 0.0

func _ready() -> void:
	GameData.update_leader_status.connect(_on_leader_update)
	
	_original_position = position
	
	if is_number_cell:
		_leader_cell	 = get_node_or_null("Leader")
		_top_text = _leader_cell.get_node_or_null("top_text")
		_leader_name = _leader_cell.get_node_or_null("leader_name")
		
		if not _leader_cell:
			push_error("FrameCellController: number cell: couldn't find levels node")
			return
		elif not _top_text:
			push_error("FrameCellController: number cell: couldn't find top_text node")
			return
		elif not _leader_name:
			push_error("FrameCellController: number cell: couldn't find leader_name node")
			return
			
	pick_position()
	if is_number_cell:
		preload_number_sprites()
		if GameData.leading_level >= 1 and not GameData.leader_team.is_empty():
			_on_leader_update(GameData.leader_team, GameData.leading_level)
	else:
		pick_animation()
		_setup_logo_letter_label()
	set_up_sliders()
	_setup_colors_drawer_ui()
	_setup_time_drawer_ui()
	_setup_volume_drawer_ui()
	_setup_hover_stats_ui()
	_apply_riso_v2()

func _process(delta: float) -> void:
	if _stats_ui and _stats_ui.visible:
		_stats_refresh_timer += delta
		if _stats_refresh_timer >= 0.2:
			_stats_refresh_timer = 0.0
			refresh_hover_stats()

	if not is_number_cell and not _is_logo_cell:
		return

	_pulse_timer += delta
	if _pulse_timer >= 1.0 / LEADER_PULSE_FPS:
		_pulse_timer -= 1.0 / LEADER_PULSE_FPS
		if is_number_cell:
			_pulse_step = (_pulse_step + 1) % LEADER_PULSE_SCALES.size()
			if _leader_cell.scale.x > 1.0:
				var s: float = LEADER_PULSE_SCALES_HOVERED[_pulse_step]
				_leader_cell.scale = Vector2(1.0 + s, 1.0 + s)
			else:
				var s: float = LEADER_PULSE_SCALES[_pulse_step]
				_leader_cell.scale = Vector2(s, s)
		elif _is_logo_cell and _logo_letter_label:
			_pulse_step = (_pulse_step + 1) % LOGO_PULSE_SCALES.size()
			var s: float = LOGO_PULSE_SCALES[_pulse_step]
			_logo_letter_label.scale = Vector2(s, s)
	
func on_mouse_entered() -> void:
	SoundManager.play_ui_hover()
	_positions.scale = Vector2(2.0, 2.0)
	if is_number_cell:
		_leader_cell.scale = Vector2(2.0, 2.0)
		_leader_cell.z_index = _leader_cell.z_index + 11
		_positions.z_index = _positions.z_index + 10
	else:
		_animations.scale = Vector2(2.0, 2.0)
		_animations.z_index = _animations.z_index + 21 if name == "Console" else _animations.z_index + 11
		_positions.z_index = _positions.z_index + 20 if name == "Console" else _positions.z_index + 10
		
	_move_to_scaled_position()
	_switch_to_scaled_layout()
	
	if fixed_animation == "Colors":
		_expand_vertical_drawer(true, COLORS_EXTRA_H_LOCAL, _colors_ui)
	elif fixed_animation == "Time":
		_expand_vertical_drawer(true, TIME_EXTRA_H_LOCAL, _time_ui)
	elif fixed_animation == "Volume":
		_expand_vertical_drawer(true, VOLUME_EXTRA_H_LOCAL, _volume_ui)
	else:
		_collider.scale = Vector2(2.0, 2.0)
	
	_show_hover_stats(true)
	if get_node_or_null("ConsoleLog"):
		ConsoleManager.console_hovered.emit()
	
func on_mouse_exited() -> void:
	if fixed_animation == "Colors":
		_expand_vertical_drawer(false, COLORS_EXTRA_H_LOCAL, _colors_ui)
	elif fixed_animation == "Time":
		_expand_vertical_drawer(false, TIME_EXTRA_H_LOCAL, _time_ui)
	elif fixed_animation == "Volume":
		_expand_vertical_drawer(false, VOLUME_EXTRA_H_LOCAL, _volume_ui)
	_remove_scaled_layout()
	_positions.scale = Vector2(1.0, 1.0)
	if is_number_cell:
		_leader_cell.scale = Vector2(1.0, 1.0)
		_leader_cell.z_index = _leader_cell.z_index - 11
		_positions.z_index = _positions.z_index - 10
	else:
		_animations.scale = Vector2(1.0, 1.0)
		_animations.z_index = _animations.z_index - 21 if name == "Console" else _animations.z_index - 11	
		_positions.z_index = _positions.z_index - 20 if name == "Console" else _positions.z_index - 10
		
	position = _original_position
	
	_collider.scale = Vector2(1.0, 1.0)
	
	_show_hover_stats(false)
	if get_node_or_null("ConsoleLog"):
		ConsoleManager.console_unhovered.emit()
		
func pick_position() -> void:
	for i in range (_positions.get_children().size()):
		var child: Node2D = _positions.get_child(i)
		child.visible = false
		
	var final_position = _positions.get_node_or_null(fixed_position)
	if final_position:
		final_position.visible = true
		_selected_position = final_position
	else:
		push_error("FrameCellController: couldn't find position node from string {%s}" % fixed_position)

func pick_animation() -> void:
	for i in range(_animations.get_children().size() - 1):
		var child: AnimatedSprite2D = _animations.get_child(i)
		child.visible = false
		
	var selected: AnimatedSprite2D = _animations.get_node_or_null(fixed_animation)
	if selected:
		selected.visible = true
		_selected_animation = selected
		_connect_colors_auto_cycle()
		return
	
	if fixed_animation != "NONE":
		push_error("FrameCellController: couldn't find animation node from string {%s}" % fixed_animation)
func preload_number_sprites() -> void:
	for i in range(8):
		_level_sprites[i + 1] = number_sprites[i]
		
	_current_max_level = _leader_cell.get_node_or_null("level")
	if not _current_max_level:
		push_error("FrameCellController: preload_number_sprite: failed to fetch level number sprite node")
	
	_current_max_level.visible = false
	_leader_level_label = Label.new()
	_leader_level_label.name = "LevelLabel"
	_leader_level_label.text = "1"
	_leader_level_label.position = Vector2(-70.0, -50.0)
	_leader_level_label.size = Vector2(140.0, 110.0)
	_leader_level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_leader_level_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_leader_level_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var zappy_font: Font = load("res://assets/fonts/ZappyDisplay-Black.ttf")
	if zappy_font:
		_leader_level_label.add_theme_font_override("font", zappy_font)
	_leader_level_label.add_theme_font_size_override("font_size", 94)
	_leader_cell.add_child(_leader_level_label)
	_top_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_leader_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_text.visible = true
	_leader_name.visible = true
	
func _move_to_scaled_position() -> void:
	match _selected_position.name:
		"top_left":
			position.x = position.x + (CELL_SIZE / 2.0) + BORDER_WIDTH / 4
			position.y = position.y + (CELL_SIZE / 2.0) + BORDER_WIDTH / 4
		"top_right":
			position.x = position.x - (CELL_SIZE / 2.0) - BORDER_WIDTH / 2
			position.y = position.y + (CELL_SIZE / 2.0) + BORDER_WIDTH / 4
		"bot_right":
			position.x = position.x - (CELL_SIZE / 2.0) - CELL_SIZE
			position.y = position.y - (CELL_SIZE / 2.0) - BORDER_WIDTH / 4
		"bot_left":
			position.x = position.x + (CELL_SIZE / 2.0) + BORDER_WIDTH / 4
			position.y = position.y - (CELL_SIZE / 2.0) - BORDER_WIDTH / 4
		"mid_left":
			if _collider.shape.get_rect().size.y == 135.0:
				position.x = position.x + (CELL_SIZE / 2.0) + BORDER_WIDTH / 4
			else:
				position.x = position.x + (CELL_SIZE / 2.0) + BORDER_WIDTH / 2
				position.y = position.y - (CELL_SIZE / 2.0) + BORDER_WIDTH / 4
		"mid_top":
			position.y = position.y + (CELL_SIZE / 2.0) + BORDER_WIDTH / 4
		"mid_right":
			position.x = position.x - (CELL_SIZE / 2.0) - BORDER_WIDTH / 4
		"mid_bottom":
			position.y = position.y - (CELL_SIZE / 2.0) - BORDER_WIDTH / 4
		_:
			position.y = position.y - (CELL_SIZE / 2.0) + BORDER_WIDTH
		
func _switch_to_scaled_layout() -> void:
	var current_position_name = String(_selected_position.name)
	var current_position: Node2D = _positions.get_node_or_null(current_position_name)
	current_position.visible = false
	
	var scaled_position = _positions.get_node_or_null("scaled")
	scaled_position.visible = true
	
	_scaled_position = scaled_position
	_is_scaled = true
	
	if _slider:
		_set_slider_to_hovered_position()

func _remove_scaled_layout() -> void:
	var current_position_name = String(_selected_position.name)
	var current_position: Node2D = _positions.get_node_or_null(current_position_name)
	current_position.visible = true
	
	_is_scaled = false
	_scaled_position = null
	var scale_position_node = _positions.get_node_or_null("scaled")
	scale_position_node.visible = false
	
	if _slider:
		_reset_slider_to_regular_position()

func set_up_sliders() -> void:
	if not is_horizontal_controller:
		return

	_slider = get_node_or_null("HorizontalSlider")
	if not _slider:
		return

	if odd:
		_slider.add_theme_icon_override("grabber", _odd_slider)
		_slider.add_theme_icon_override("grabber_highlight", _odd_slider)
		_slider.add_theme_icon_override("grabber_disabled", _odd_slider)
		
	_slider.min_value = 0
	_slider.step = 1
	_slider.visible = true
	match _selected_animation.name:
		"Volume":
			_slider.max_value = SoundManager.SNAP_STEPS
			@warning_ignore("integer_division")
			_current_volume_step = clampi(int(round(float(SoundManager.volume) / float(100 / SoundManager.SNAP_STEPS))), 0, SoundManager.SNAP_STEPS)
			_slider.value = _current_volume_step
			
			_slider.value_changed.connect(func(v):
				_current_volume_step = int(v)
				@warning_ignore("integer_division")
				SoundManager.volume = int(v) * (100 / SoundManager.SNAP_STEPS)
			)

		"Colors":
			_slider.max_value = ColorManager.SNAP_STEPS
			_slider.value = _current_color_step
			
			_slider.value_changed.connect(func(v):
				_current_color_step = int(v)
				ColorManager.set_ink_shimmer(v / (100.0 / SoundManager.SNAP_STEPS))
			)
			
		"Time":
			_slider.max_value = TimeManager.TIME_STEPS
			_slider.value = _current_time_step
			
			_slider.value_changed.connect(func(v):
				_current_time_step = int(v)
				TimeManager.set_time_value(int(v))
			)
			
func _set_slider_to_hovered_position() -> void:
	_slider.z_index += 30
	_slider.position.x -= 35
	_slider.position.y += 37
	_slider.scale = Vector2(2.0, 2.0)
	
func _reset_slider_to_regular_position() -> void:
	_slider.z_index -= 30
	_slider.position.x += 35
	_slider.position.y -= 37
	_slider.scale = Vector2(1.0, 1.0)

func _on_leader_update(new_leader: String, new_level: int) -> void:
	if not is_number_cell:
		return
	
	GameData.leader_team = new_leader
	GameData.leading_level = new_level
	
	new_leader = new_leader.to_upper()
	_leader_name.text = TextHelper.bold(new_leader)
	_leader_name.text = TextHelper.center(_leader_name.text)
	_leader_name.text = TextHelper.size(_leader_name.text, 16)
	if _leader_level_label:
		_leader_level_label.text = str(new_level)

static func _get_riso_mat(cov: Vector3, mode: int) -> ShaderMaterial:
	var key := "%s_%d" % [cov, mode]
	if not _riso_mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = RISO_2D_SHADER
		m.set_shader_parameter("ink0_coverage", cov.x)
		m.set_shader_parameter("ink1_coverage", cov.y)
		m.set_shader_parameter("ink2_coverage", cov.z)
		m.set_shader_parameter("coverage_mode", mode)
		_riso_mats[key] = m
	return _riso_mats[key]

func _apply_riso_v2() -> void:
	# 1. Cell borders (separated paper gutters) & alternating Purple / Yellow backgrounds
	var mat_knockout := _get_riso_mat(COV_KNOCKOUT, 0)
	var mat_inner    := _get_riso_mat(COV_CELL_ODD if odd else COV_CELL_EVEN, 0)
	if _positions:
		for layout in _positions.get_children():
			var outer: CanvasItem = layout.get_node_or_null("Outer")
			if outer:
				outer.visible = not TRANSPARENT_BORDERS
				outer.material = mat_knockout
			var inner: CanvasItem = layout.get_node_or_null("Inner")
			if inner:
				inner.material = mat_inner

	# 2. Animated sprites (Characters & Resources stay in Darkness mode)
	if fixed_animation in RESOURCE_ANIMS or fixed_animation in PLAYER_ANIMS:
		var mat_art := _get_riso_mat(COV_ART_RESOURCE, 2) if fixed_animation in RESOURCE_ANIMS else _get_riso_mat(COV_ART_PLAYER, 2)
		if _animations:
			for anim in _animations.get_children():
				if anim is CanvasItem:
					anim.material = mat_art

	# 3. Group-3 UI cells (ZAPPY! letters, icons, sliders, Leader, Console)
	_apply_group3_style()

func _apply_riso_to_labels(node: Node, mat: Material) -> void:
	if node is RichTextLabel or node is Label:
		node.material = mat
	for child in node.get_children():
		_apply_riso_to_labels(child, mat)


func _apply_group3_style() -> void:
	var mat_white := _get_riso_mat(COV_KNOCKOUT, 0)
	var mat_dark  := _get_riso_mat(COV_CELL_ODD, 0)
	var mat_light := _get_riso_mat(COV_CELL_EVEN, 0)
	var content_mat: Material = mat_light if odd else mat_dark

	var is_character_or_resource := (fixed_animation in RESOURCE_ANIMS) or (fixed_animation in PLAYER_ANIMS)
	if _animations and not is_character_or_resource:
		for anim in _animations.get_children():
			if anim is CanvasItem:
				anim.material = content_mat

	if _logo_letter_label:
		_logo_letter_label.material = content_mat

	if _leader_cell and is_number_cell:
		if not _current_max_level:
			_current_max_level = _leader_cell.get_node_or_null("level")
		if _current_max_level:
			_current_max_level.material = content_mat
		if _leader_level_label:
			_leader_level_label.material = content_mat
		if _top_text:
			_top_text.material = content_mat
		if _leader_name:
			_leader_name.material = content_mat

	var console_log := get_node_or_null("ConsoleLog")
	if console_log:
		_apply_riso_to_labels(console_log, mat_white)

	if _slider:
		_slider.material = content_mat
func get_hovered_rect_px() -> Vector4:
	var layout: Node = _scaled_position if _is_scaled and _scaled_position else _selected_position
	if layout:
		var rect_node: Control = layout.get_node_or_null("Outer") as Control
		if not rect_node or not rect_node.visible:
			rect_node = layout.get_node_or_null("Inner") as Control
		if rect_node:
			var xf: Transform2D = rect_node.get_global_transform_with_canvas()
			var tl: Vector2 = xf * Vector2.ZERO
			var br: Vector2 = xf * rect_node.size
			var min_p := Vector2(minf(tl.x, br.x), minf(tl.y, br.y))
			var sz := Vector2(absf(br.x - tl.x), absf(br.y - tl.y))
			return Vector4(min_p.x, min_p.y, sz.x, sz.y)
	return Vector4.ZERO

func _connect_colors_auto_cycle() -> void:
	if not is_horizontal_controller or fixed_animation != "Colors" or not _selected_animation:
		return
	if not _selected_animation.frame_changed.is_connected(_on_colors_anim_frame_changed):
		_selected_animation.frame_changed.connect(_on_colors_anim_frame_changed)

func _on_colors_anim_frame_changed() -> void:
	if ColorManager.auto_cycle_enabled:
		ColorManager.next_palette()
func _setup_colors_drawer_ui() -> void:
	if fixed_animation != "Colors":
		return
	var scaled_node: Node = _positions.get_node_or_null("scaled")
	if scaled_node:
		var outer: Control = scaled_node.get_node_or_null("Outer") as Control
		var inner: Control = scaled_node.get_node_or_null("Inner") as Control
		if outer:
			_colors_orig_outer_top = outer.offset_top
		if inner:
			_colors_orig_inner_top = inner.offset_top

	var mat_ink := _get_riso_mat(COV_CELL_ODD, 0)
	var mat_direct := _get_riso_mat(Vector3(1.0, 1.0, 1.0), 3) # DirectRGB for inverted buttons
	var font_bold: Font = load("res://assets/fonts/JetBrainsMono-ExtraBold.ttf")

	_colors_ui = VBoxContainer.new()
	_colors_ui.visible = false
	_colors_ui.z_index = 35
	_colors_ui.position = Vector2(-120.0, -145.0)
	_colors_ui.size = Vector2(240.0, 265.0)
	_colors_ui.add_theme_constant_override("separation", 4)
	add_child(_colors_ui)

	# Slider caption
	var boil_lbl := Label.new()
	boil_lbl.text = "PRESS BOIL"
	boil_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boil_lbl.material = mat_ink
	if font_bold:
		boil_lbl.add_theme_font_override("font", font_bold)
	boil_lbl.add_theme_font_size_override("font_size", 17)
	_colors_ui.add_child(boil_lbl)

	var boil_spacer := Control.new()
	boil_spacer.custom_minimum_size = Vector2(0, 4)
	boil_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	boil_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_colors_ui.add_child(boil_spacer)

	# Palette stepper row: <  PALETTE NAME  >
	var pal_row := HBoxContainer.new()
	pal_row.add_theme_constant_override("separation", 4)
	var prev_btn := _make_riso_btn("<", font_bold, mat_direct, false)
	prev_btn.custom_minimum_size = Vector2(30, 28)
	prev_btn.pressed.connect(func(): ColorManager.prev_palette())
	_colors_pal_label = Label.new()
	_colors_pal_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_colors_pal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_colors_pal_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_colors_pal_label.material = mat_ink
	if font_bold:
		_colors_pal_label.add_theme_font_override("font", font_bold)
	_colors_pal_label.add_theme_font_size_override("font_size", 16)
	var next_btn := _make_riso_btn(">", font_bold, mat_direct, false)
	next_btn.custom_minimum_size = Vector2(30, 28)
	next_btn.pressed.connect(func(): ColorManager.next_palette())
	pal_row.add_child(prev_btn)
	pal_row.add_child(_colors_pal_label)
	pal_row.add_child(next_btn)
	_colors_ui.add_child(pal_row)

	# Auto-cycle + Reset row
	var util_row := HBoxContainer.new()
	util_row.add_theme_constant_override("separation", 4)
	_colors_auto_btn = _make_riso_btn("AUTO: OFF", font_bold, mat_direct, true)
	_colors_auto_btn.custom_minimum_size = Vector2(0, 28)
	_colors_auto_btn.add_theme_font_size_override("font_size", 12)
	_colors_auto_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_colors_auto_btn.toggled.connect(func(on: bool): ColorManager.set_auto_cycle(on))
	var reset_btn := _make_riso_btn("RESET", font_bold, mat_direct, false)
	reset_btn.custom_minimum_size = Vector2(74, 28)
	reset_btn.add_theme_font_size_override("font_size", 12)
	reset_btn.pressed.connect(func():
		ColorManager.set_palette_index(ColorManager.current_palette_index)
		ColorManager.set_misreg_step(1)
		ColorManager.set_dot_pitch_step(0)
	)
	util_row.add_child(_colors_auto_btn)
	util_row.add_child(reset_btn)
	_colors_ui.add_child(util_row)

	# Press controls row: REG | DOT
	var press_row := HBoxContainer.new()
	press_row.add_theme_constant_override("separation", 4)
	_colors_misreg_btn = _make_riso_btn("REG: 1X", font_bold, mat_direct, false)
	_colors_misreg_btn.custom_minimum_size = Vector2(0, 28)
	_colors_misreg_btn.add_theme_font_size_override("font_size", 12)
	_colors_misreg_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_colors_misreg_btn.pressed.connect(func(): ColorManager.cycle_misreg())
	_colors_dot_btn = _make_riso_btn("DOT: AUTO", font_bold, mat_direct, false)
	_colors_dot_btn.custom_minimum_size = Vector2(0, 28)
	_colors_dot_btn.add_theme_font_size_override("font_size", 12)
	_colors_dot_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_colors_dot_btn.pressed.connect(func(): ColorManager.cycle_dot_pitch())
	press_row.add_child(_colors_misreg_btn)
	press_row.add_child(_colors_dot_btn)
	_colors_ui.add_child(press_row)

	# Slot tabs: INK 0 | INK 1 | INK 2 | PAPER
	var slot_row := HBoxContainer.new()
	slot_row.add_theme_constant_override("separation", 4)
	var labels := ["INK 0", "INK 1", "INK 2", "PAPER"]
	for i in range(labels.size()):
		var b := _make_riso_btn(labels[i], font_bold, mat_direct, true)
		b.custom_minimum_size = Vector2(0, 28)
		b.add_theme_font_size_override("font_size", 13)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.button_pressed = (i == active_color_slot)
		var idx := i
		b.pressed.connect(func(): _select_color_slot(idx))
		slot_row.add_child(b)
		_colors_slot_btns.append(b)
	_colors_ui.add_child(slot_row)

	# Riso-printed casing for the HUD true-color swatches
	_colors_swatch_tray = PanelContainer.new()
	_colors_swatch_tray.custom_minimum_size = Vector2(240, 100)
	_colors_swatch_tray.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_colors_swatch_tray.material = mat_direct
	var tray_sb := StyleBoxFlat.new()
	tray_sb.bg_color = Color(COV_CELL_ODD.x, COV_CELL_ODD.y, COV_CELL_ODD.z, 1.0)
	tray_sb.border_color = Color(COV_CELL_ODD.x, COV_CELL_ODD.y, COV_CELL_ODD.z, 1.0)
	tray_sb.set_border_width_all(2)
	_colors_swatch_tray.add_theme_stylebox_override("panel", tray_sb)
	_colors_ui.add_child(_colors_swatch_tray)

	ColorManager.palette_changed.connect(_sync_colors_ui)
	ColorManager.auto_cycle_changed.connect(_sync_colors_auto_ui)
	ColorManager.misreg_scale_changed.connect(_sync_colors_misreg_ui)
	ColorManager.dot_pitch_changed.connect(_sync_colors_dot_ui)
	_sync_colors_ui(ColorManager.get_palette())
	_sync_colors_auto_ui(ColorManager.auto_cycle_enabled)
	_sync_colors_misreg_ui(ColorManager.get_misreg_scale())
	_sync_colors_dot_ui(ColorManager.dot_pitch_index)

func _make_riso_btn(text: String, font_bold: Font, mat_direct: Material, toggleable: bool, fg_cov: Vector3 = COV_CELL_ODD, inv_text_cov: Vector3 = COV_KNOCKOUT) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = toggleable
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 32)
	b.material = mat_direct
	if font_bold:
		b.add_theme_font_override("font", font_bold)
	b.add_theme_font_size_override("font_size", 13)

	var c_dark := Color(fg_cov.x, fg_cov.y, fg_cov.z, 1.0)
	var c_hover := Color(COV_ART_RESOURCE.x, COV_ART_RESOURCE.y, COV_ART_RESOURCE.z, 1.0)
	var c_paper := Color(inv_text_cov.x, inv_text_cov.y, inv_text_cov.z, 1.0)

	var sb_norm := StyleBoxFlat.new()
	sb_norm.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	sb_norm.border_color = c_dark
	sb_norm.set_border_width_all(2)
	sb_norm.set_content_margin_all(3)

	var sb_pressed := StyleBoxFlat.new()
	sb_pressed.bg_color = c_dark
	sb_pressed.border_color = c_dark
	sb_pressed.set_border_width_all(2)
	sb_pressed.set_content_margin_all(3)

	var sb_hover := StyleBoxFlat.new()
	sb_hover.bg_color = c_hover
	sb_hover.border_color = c_dark
	sb_hover.set_border_width_all(2)
	sb_hover.set_content_margin_all(3)

	b.add_theme_stylebox_override("normal", sb_norm)
	b.add_theme_stylebox_override("hover", sb_hover)
	b.add_theme_stylebox_override("pressed", sb_pressed)
	b.add_theme_stylebox_override("hover_pressed", sb_hover)
	b.add_theme_color_override("font_color", c_dark)
	b.add_theme_color_override("font_hover_color", c_paper)
	b.add_theme_color_override("font_pressed_color", c_paper)
	b.add_theme_color_override("font_hover_pressed_color", c_paper)
	b.mouse_entered.connect(func(): SoundManager.play_ui_hover())
	b.pressed.connect(func(): SoundManager.play_ui_click())
	return b

func _select_color_slot(slot_idx: int) -> void:
	active_color_slot = slot_idx
	for i in range(_colors_slot_btns.size()):
		_colors_slot_btns[i].button_pressed = (i == active_color_slot)
	color_slot_changed.emit(active_color_slot)

func _sync_colors_ui(p: Dictionary) -> void:
	if _colors_pal_label:
		_colors_pal_label.text = str(p.get("name", "Palette")).to_upper()

func _sync_colors_auto_ui(enabled: bool) -> void:
	if _colors_auto_btn:
		_colors_auto_btn.set_pressed_no_signal(enabled)
		_colors_auto_btn.text = "AUTO: ON" if enabled else "AUTO: OFF"

func _sync_colors_misreg_ui(val: float) -> void:
	if _colors_misreg_btn:
		_colors_misreg_btn.text = "REG: %dX" % int(round(val))

func _sync_colors_dot_ui(_idx: int) -> void:
	if _colors_dot_btn:
		_colors_dot_btn.text = "DOT: %s" % ColorManager.get_dot_pitch_label()

func _expand_vertical_drawer(expanded: bool, extra_h_local: float, ui_node: Control) -> void:
	var scaled_node: Node = _positions.get_node_or_null("scaled")
	var extra_px := extra_h_local * 2.0
	if scaled_node:
		var outer: Control = scaled_node.get_node_or_null("Outer") as Control
		var inner: Control = scaled_node.get_node_or_null("Inner") as Control
		if outer:
			outer.offset_top = _colors_orig_outer_top - extra_h_local if expanded else _colors_orig_outer_top
		if inner:
			inner.offset_top = _colors_orig_inner_top - extra_h_local if expanded else _colors_orig_inner_top

	if expanded:
		_animations.position.y = -extra_px - 2.0
		if _slider:
			_slider.position.y -= (extra_px + 2.0)
		_collider.scale = Vector2(2.0, 2.0 + extra_px / float(CELL_SIZE))
		_collider.position.y = -extra_px * 0.5
		if ui_node:
			ui_node.visible = true
	else:
		_animations.position.y = 0.0
		if _slider:
			_slider.position.y += (extra_px + 2.0)
		_collider.scale = Vector2(1.0, 1.0)
		_collider.position.y = 0.0
		if ui_node:
			ui_node.visible = false

func _setup_time_drawer_ui() -> void:
	if fixed_animation != "Time":
		return
	var scaled_node: Node = _positions.get_node_or_null("scaled")
	if scaled_node:
		var outer: Control = scaled_node.get_node_or_null("Outer") as Control
		var inner: Control = scaled_node.get_node_or_null("Inner") as Control
		if outer:
			_colors_orig_outer_top = outer.offset_top
		if inner:
			_colors_orig_inner_top = inner.offset_top

	var mat_ink := _get_riso_mat(COV_CELL_EVEN, 0)
	var mat_direct := _get_riso_mat(Vector3(1.0, 1.0, 1.0), 3)
	var font_bold: Font = load("res://assets/fonts/JetBrainsMono-ExtraBold.ttf")
	var font_med: Font = load("res://assets/fonts/JetBrainsMono-Medium.ttf")

	_time_ui = VBoxContainer.new()
	_time_ui.visible = false
	_time_ui.z_index = 35
	_time_ui.position = Vector2(-120.0, -280.0)
	_time_ui.size = Vector2(240.0, 404.0)
	_time_ui.add_theme_constant_override("separation", 6)
	add_child(_time_ui)

	# Speed label
	_time_speed_label = Label.new()
	_time_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_time_speed_label.material = mat_ink
	if font_bold:
		_time_speed_label.add_theme_font_override("font", font_bold)
	_time_speed_label.add_theme_font_size_override("font_size", 17)
	_time_ui.add_child(_time_speed_label)

	var sp1 := Control.new()
	sp1.custom_minimum_size = Vector2(0, 10)
	sp1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_time_ui.add_child(sp1)

	# Quick-action buttons row 1: PAUSE | TOOLTIPS
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 6)
	_time_pause_btn = _make_riso_btn("PAUSE [SPC]", font_bold, mat_direct, true, COV_CELL_EVEN, COV_CELL_ODD)
	_time_pause_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time_pause_btn.toggled.connect(func(on: bool): pause_toggled.emit(on))
	_time_tooltips_btn = _make_riso_btn("TIPS: ON", font_bold, mat_direct, true, COV_CELL_EVEN, COV_CELL_ODD)
	_time_tooltips_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time_tooltips_btn.button_pressed = true
	_time_tooltips_btn.toggled.connect(func(on: bool): tooltips_toggled.emit(on))
	row1.add_child(_time_pause_btn)
	row1.add_child(_time_tooltips_btn)
	_time_ui.add_child(row1)

	# Quick-action row 2: RESET CAM | FOLLOW
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	var reset_cam_btn := _make_riso_btn("RESET [R]", font_bold, mat_direct, false, COV_CELL_EVEN, COV_CELL_ODD)
	reset_cam_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_cam_btn.pressed.connect(func(): camera_reset_requested.emit())
	_time_follow_btn = _make_riso_btn("FOLLOW: OFF", font_bold, mat_direct, true, COV_CELL_EVEN, COV_CELL_ODD)
	_time_follow_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time_follow_btn.pressed.connect(func(): follow_cycle_requested.emit())
	row2.add_child(reset_cam_btn)
	row2.add_child(_time_follow_btn)
	_time_ui.add_child(row2)

	var sp2 := Control.new()
	sp2.custom_minimum_size = Vector2(0, 4)
	sp2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_time_ui.add_child(sp2)

	# Controls header
	var ctrl_hdr := Label.new()
	ctrl_hdr.text = "── CONTROLS ──"
	ctrl_hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ctrl_hdr.material = mat_ink
	if font_bold:
		ctrl_hdr.add_theme_font_override("font", font_bold)
	ctrl_hdr.add_theme_font_size_override("font_size", 15)
	_time_ui.add_child(ctrl_hdr)

	# Compact keybind cheat sheet (ExtraBold 13px for Riso halftone clarity)
	var binds := [
		["WASD / DRAG", "PAN BOARD"],
		["Q / E", "ROTATE CAM"],
		["SCROLL", "ZOOM"],
		["R", "RESET CAM"],
		["F / SH+F", "FOLLOW"],
		["O", "ORNAMENTS"],
		["SPACE", "PAUSE"],
		["T", "TOOLTIPS"],
		["C / SH+C", "PALETTE"],
		["P", "AUTO PAL"],
		["M", "MUTE AUDIO"],
		["F12", "CAPTURE"],
	]
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 2)
	for pair in binds:
		var k_lbl := Label.new()
		k_lbl.text = pair[0]
		k_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		k_lbl.material = mat_ink
		if font_bold:
			k_lbl.add_theme_font_override("font", font_bold)
		k_lbl.add_theme_font_size_override("font_size", 15)
		var v_lbl := Label.new()
		v_lbl.text = pair[1]
		v_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		v_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v_lbl.material = mat_ink
		if font_bold:
			v_lbl.add_theme_font_override("font", font_bold)
		v_lbl.add_theme_font_size_override("font_size", 15)
		grid.add_child(k_lbl)
		grid.add_child(v_lbl)
	_time_ui.add_child(grid)

	TimeManager.time_value_changed.connect(_sync_time_speed_label)
	_sync_time_speed_label(TimeManager.current_time_unit)

func _sync_time_speed_label(t_val: int) -> void:
	if _time_speed_label:
		_time_speed_label.text = "GAME SPEED  t=%d" % t_val

func sync_tooltips_state(enabled: bool) -> void:
	if _time_tooltips_btn:
		_time_tooltips_btn.set_pressed_no_signal(enabled)
		_time_tooltips_btn.text = "TIPS: ON" if enabled else "TIPS: OFF"

func sync_pause_state(paused: bool) -> void:
	if _time_pause_btn:
		_time_pause_btn.set_pressed_no_signal(paused)
		_time_pause_btn.text = "RESUMED" if not paused else "PAUSED"
		if not paused:
			_time_pause_btn.text = "PAUSE [SPC]"


func get_swatch_tray_rect_px() -> Vector4:
	if _colors_swatch_tray and _colors_swatch_tray.visible:
		var xf: Transform2D = _colors_swatch_tray.get_global_transform_with_canvas()
		var tl: Vector2 = xf * Vector2.ZERO
		var br: Vector2 = xf * _colors_swatch_tray.size
		var min_p := Vector2(minf(tl.x, br.x), minf(tl.y, br.y))
		var sz := Vector2(absf(br.x - tl.x), absf(br.y - tl.y))
		return Vector4(min_p.x, min_p.y, sz.x, sz.y)
	return Vector4.ZERO

func _setup_logo_letter_label() -> void:
	if not (fixed_animation in LOGO_ANIMS):
		return
	_is_logo_cell = true
	if _selected_animation:
		_selected_animation.visible = false

	var phase_map := {"Z": 0, "A": 5, "P1": 4, "P2": 3, "Y": 2, "!": 1}
	_pulse_step = int(phase_map.get(name, 0))

	_logo_letter_label = Label.new()
	_logo_letter_label.name = "LogoLetterLabel"
	_logo_letter_label.text = "P" if fixed_animation == "P2" else fixed_animation
	_logo_letter_label.position = Vector2(-90.0, -80.0)
	_logo_letter_label.size = Vector2(180.0, 180.0)
	_logo_letter_label.pivot_offset = Vector2(90.0, 90.0)
	_logo_letter_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_logo_letter_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_logo_letter_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var zappy_font: Font = load("res://assets/fonts/ZappyDisplay-Black.ttf")
	if zappy_font:
		_logo_letter_label.add_theme_font_override("font", zappy_font)
	_logo_letter_label.add_theme_font_size_override("font_size", 138)
	var s: float = LOGO_PULSE_SCALES[_pulse_step]
	_logo_letter_label.scale = Vector2(s, s)
	_animations.add_child(_logo_letter_label)

func is_resource_cell() -> bool:
	return not is_number_cell and (fixed_animation in RESOURCE_ANIMS)

func is_player_cell() -> bool:
	return not is_number_cell and (fixed_animation in PLAYER_ANIMS)

func _setup_hover_stats_ui() -> void:
	if not (is_resource_cell() or is_player_cell()):
		return
	var mat_ink: Material = _get_riso_mat(COV_CELL_EVEN if odd else COV_CELL_ODD, 0)
	var font_title: Font = load("res://assets/fonts/ZappyDisplay-Regular.ttf")
	var font_body: Font = load("res://assets/fonts/JetBrainsMono-ExtraBold.ttf")

	_stats_ui = Control.new()
	_stats_ui.name = "HoverStatsUI"
	_stats_ui.visible = false
	_stats_ui.z_index = 35
	_stats_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stats_ui)

	_stats_title = Label.new()
	_stats_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stats_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_stats_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stats_title.material = mat_ink
	if font_title:
		_stats_title.add_theme_font_override("font", font_title)
	_stats_title.add_theme_font_size_override("font_size", 18)
	_stats_ui.add_child(_stats_title)

	_stats_body = Label.new()
	_stats_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stats_body.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_stats_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stats_body.material = mat_ink
	if font_body:
		_stats_body.add_theme_font_override("font", font_body)
	_stats_body.add_theme_font_size_override("font_size", 14)
	_stats_body.add_theme_constant_override("line_spacing", 2)
	_stats_ui.add_child(_stats_body)

func _get_scaled_inner_bounds() -> Rect2:
	var scaled_node: Node = _positions.get_node_or_null("scaled")
	if scaled_node:
		var inner: Control = scaled_node.get_node_or_null("Inner") as Control
		if inner:
			return Rect2(
				Vector2(inner.offset_left, inner.offset_top) * 2.0,
				Vector2(inner.offset_right - inner.offset_left, inner.offset_bottom - inner.offset_top) * 2.0
			)
	return Rect2(Vector2(-129.0, -129.0), Vector2(258.0, 258.0))

func refresh_hover_stats() -> void:
	if not _stats_ui:
		return
	var rect := _get_scaled_inner_bounds()
	var pad := 10.0
	var w := rect.size.x - pad * 2.0

	if is_resource_cell():
		var res_key := fixed_animation.to_lower()
		var map_total := 0
		var tile_count := 0
		for t in GameData.tiles.values():
			var q: int = int(t.resources.get(res_key, 0))
			if q > 0:
				map_total += q
				tile_count += 1
		var held := 0
		for p in GameData.players.values():
			held += int(p.inventory.get(res_key, 0))
		_stats_title.text = fixed_animation.to_upper()
		_stats_body.text = "MAP: %d (%d TILES)\nHELD: %d" % [map_total, tile_count, held]
	elif is_player_cell():
		var slot := GameConfig.TEAM_MASCOTS.find(fixed_animation.to_lower())
		var team_name := ""
		for t_key in GameData.teams.keys():
			if str(t_key).to_lower() == fixed_animation.to_lower():
				team_name = str(t_key)
				break
		if team_name.is_empty() and slot >= 0 and slot < GameData.teams.keys().size():
			team_name = str(GameData.teams.keys()[slot])
		if team_name.is_empty():
			_stats_title.text = "EMPTY SLOT"
			_stats_body.text = "NOT IN PLAY"
		else:
			var alive := 0
			var max_lvl := 0
			var food_total := 0
			for p in GameData.players.values():
				if str(p.team) == team_name:
					alive += 1
					max_lvl = maxi(max_lvl, int(p.level))
					food_total += int(p.inventory.get("nourriture", 0))
			_stats_title.text = team_name.to_upper()
			var hint := "FOLLOWING" if followed_team_name == team_name else "CLICK TO FOLLOW"
			_stats_body.text = "ALIVE: %d  MAX LVL: %d\nFOOD: %d  •  %s" % [alive, max_lvl, food_total, hint]

	# Unified layout: Title top -> scaled sprite in clear middle -> Stats bottom
	var is_tall := rect.size.y > 300.0
	var spr_scale := 1.65 if is_tall else 1.42
	_animations.scale = Vector2(spr_scale, spr_scale)
	_animations.position = Vector2(0.0, -6.0)
	_stats_title.position = Vector2(rect.position.x + pad, rect.position.y + 8.0)
	_stats_title.size = Vector2(w, 28.0)
	_stats_body.position = Vector2(rect.position.x + pad, rect.end.y - 46.0)
	_stats_body.size = Vector2(w, 40.0)

func _show_hover_stats(show: bool) -> void:
	if not _stats_ui:
		return
	_stats_ui.visible = show
	if show:
		_stats_refresh_timer = 0.0
		refresh_hover_stats()
	else:
		_animations.position = Vector2.ZERO

func sync_follow_state(label: String, active: bool) -> void:
	if _time_follow_btn:
		_time_follow_btn.set_pressed_no_signal(active)
		_time_follow_btn.text = label

func _setup_volume_drawer_ui() -> void:
	if fixed_animation != "Volume":
		return
	var scaled_node: Node = _positions.get_node_or_null("scaled")
	if scaled_node:
		var outer: Control = scaled_node.get_node_or_null("Outer") as Control
		var inner: Control = scaled_node.get_node_or_null("Inner") as Control
		if outer:
			_colors_orig_outer_top = outer.offset_top
		if inner:
			_colors_orig_inner_top = inner.offset_top

	var fg_cov: Vector3 = COV_CELL_EVEN if odd else COV_CELL_ODD
	var inv_cov: Vector3 = COV_CELL_ODD if odd else COV_CELL_EVEN
	var mat_ink := _get_riso_mat(fg_cov, 0)
	var mat_direct := _get_riso_mat(Vector3(1.0, 1.0, 1.0), 3)
	var font_bold: Font = load("res://assets/fonts/JetBrainsMono-ExtraBold.ttf")

	_volume_ui = VBoxContainer.new()
	_volume_ui.visible = false
	_volume_ui.z_index = 35
	_volume_ui.position = Vector2(-116.0, -20.0)
	_volume_ui.size = Vector2(232.0, 142.0)
	_volume_ui.add_theme_constant_override("separation", 4)
	add_child(_volume_ui)

	_volume_master_label = Label.new()
	_volume_master_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_volume_master_label.material = mat_ink
	if font_bold:
		_volume_master_label.add_theme_font_override("font", font_bold)
	_volume_master_label.add_theme_font_size_override("font_size", 16)
	_volume_ui.add_child(_volume_master_label)

	var vol_spacer := Control.new()
	vol_spacer.custom_minimum_size = Vector2(0, 6)
	vol_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_volume_ui.add_child(vol_spacer)

	_volume_mute_btn = _make_riso_btn("SOUND: ON [M]", font_bold, mat_direct, true, fg_cov, inv_cov)
	_volume_mute_btn.custom_minimum_size = Vector2(0, 26)
	_volume_mute_btn.add_theme_font_size_override("font_size", 12)
	_volume_mute_btn.toggled.connect(func(on: bool): SoundManager.set_muted(not on))
	_volume_ui.add_child(_volume_mute_btn)

	var layer_specs := [
		{"key": "drone",  "label": "DRONE"},
		{"key": "chimes", "label": "CHIMES"},
		{"key": "ui",     "label": "UI"},
	]
	for spec in layer_specs:
		var key: String = spec["key"]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)

		var name_lbl := Label.new()
		name_lbl.text = spec["label"]
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_lbl.material = mat_ink
		if font_bold:
			name_lbl.add_theme_font_override("font", font_bold)
		name_lbl.add_theme_font_size_override("font_size", 13)

		var minus_btn := _make_riso_btn("-", font_bold, mat_direct, false, fg_cov, inv_cov)
		minus_btn.custom_minimum_size = Vector2(30, 24)
		minus_btn.pressed.connect(func(): _step_audio_layer(key, -10))

		var val_lbl := Label.new()
		val_lbl.custom_minimum_size = Vector2(44, 24)
		val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		val_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		val_lbl.material = mat_ink
		if font_bold:
			val_lbl.add_theme_font_override("font", font_bold)
		val_lbl.add_theme_font_size_override("font_size", 13)
		_volume_layer_labels[key] = val_lbl

		var plus_btn := _make_riso_btn("+", font_bold, mat_direct, false, fg_cov, inv_cov)
		plus_btn.custom_minimum_size = Vector2(30, 24)
		plus_btn.pressed.connect(func(): _step_audio_layer(key, 10))

		row.add_child(name_lbl)
		row.add_child(minus_btn)
		row.add_child(val_lbl)
		row.add_child(plus_btn)
		_volume_ui.add_child(row)

	SoundManager.volume_changed.connect(_sync_volume_ui)
	SoundManager.mute_changed.connect(func(_m: bool): _sync_volume_ui())
	_sync_volume_ui()

func _step_audio_layer(layer_key: String, delta_pct: int) -> void:
	match layer_key:
		"drone":  SoundManager.set_soundscape_volume(SoundManager.soundscape_volume + delta_pct)
		"chimes": SoundManager.set_chimes_volume(SoundManager.chimes_volume + delta_pct)
		"ui":     SoundManager.set_ui_volume(SoundManager.ui_volume + delta_pct)

func _sync_volume_ui() -> void:
	if _volume_master_label:
		if SoundManager.is_muted:
			_volume_master_label.text = "MASTER  MUTED"
		else:
			_volume_master_label.text = "MASTER  %d%%" % SoundManager.volume
	if _volume_mute_btn:
		_volume_mute_btn.set_pressed_no_signal(not SoundManager.is_muted)
		_volume_mute_btn.text = "SOUND: OFF [M]" if SoundManager.is_muted else "SOUND: ON [M]"
	if _volume_layer_labels.has("drone"):
		_volume_layer_labels["drone"].text = "%d%%" % SoundManager.soundscape_volume
	if _volume_layer_labels.has("chimes"):
		_volume_layer_labels["chimes"].text = "%d%%" % SoundManager.chimes_volume
	if _volume_layer_labels.has("ui"):
		_volume_layer_labels["ui"].text = "%d%%" % SoundManager.ui_volume
