extends Control

@onready var _camera_rig: Node3D = %CameraRig
@onready var game_sub_viewport: SubViewport = %GameSubViewport
@onready var logo_viewport: SubViewport = %LogoViewport
@onready var post_processing: SubViewportContainer = $PostProcessing
@onready var tooltips: Control = $PostProcessing/Compositor/Tooltips
@onready var start_button: Button = $PostProcessing/Compositor/StartButton
@onready var compositor: SubViewport = $PostProcessing/Compositor

@export var map_size := Vector2i(10, 10)
@export var logo_scale := 1.0

var _hovered_tile: TileController = null
var _hovered_player: PlayerController = null
var _hovered_resource: Area3D = null
var _hovered_cell: FrameCellController = null

var _shader: ShaderMaterial = null
var _color_drawer: Control = null
var _ornament_layer: Node3D = null
var _ornaments_enabled: bool = true
var _tooltips_enabled: bool = true
const TITLE_SCENE: String = "res://scenes/screens/TitleScreen.tscn"
const RISO_2D_SHADER: Shader = preload("res://addons/riso_v2/riso_v2_2d.gdshader")
const PAUSE_COV_INK    := Vector3(0.75, 0.80, 0.0)
const PAUSE_COV_ACCENT := Vector3(0.15, 0.0,  0.95)
const PAUSE_COV_HOVER  := Vector3(1.0,  0.0,  0.60)

var _game_paused: bool = false
var _game_is_over: bool = false
var _server_clock_started: bool = false
var _server_paused_by_us: bool = false
var _pause_layer: Control = null
var _pause_card: PanelContainer = null
var _pause_pal_lbl: Label = null
var _pause_audio_btn: Button = null
var _pause_display_btn: Button = null
var _endgame_layer: Control = null
var _endgame_card: PanelContainer = null
var _endgame_reopen_btn: Button = null
var _endgame_winner_lbl: Label = null
var _endgame_winner_sub_lbl: Label = null
var _endgame_mascot_holder: Control = null
var _endgame_rankings_vb: VBoxContainer = null
var _endgame_stats_lbl: Label = null
var _time_cell: FrameCellController = null
var _follow_mode: String = "" # "" = off, "__LEADER__" = overall leader, or team name
var _last_cam_xform := Transform3D.IDENTITY

func _ready() -> void:
	var _boot_root := get_tree().root
	_boot_root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	_boot_root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	_boot_root.content_scale_size = Vector2i(1080, 1080)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame_root := get_node_or_null("PostProcessing/Compositor/FrameRoot") as Control
	if frame_root:
		frame_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	TooltipManager.initialize($PostProcessing/Compositor/Tooltips)
	GameData.world_initialized.connect(_on_world_initialized, CONNECT_ONE_SHOT)
	
	ColorManager.ink_shimmer_changed.connect(_on_ink_shimmer_changed)
	ColorManager.palette_changed.connect(_on_palette_changed)
	ColorManager.misreg_scale_changed.connect(_on_misreg_scale_changed)
	ColorManager.dot_pitch_changed.connect(func(_idx: int): _update_board_halftone_pitch())
	TimeManager.time_value_changed.connect(_on_time_value_changed)
	
	_fetch_shader_material()
	_setup_color_drawer()
	_setup_ornament_layer()
	_setup_time_cell()
	_setup_pause_menu()
	_setup_endgame_overlay()
	if _camera_rig and _camera_rig.has_signal("follow_interrupted"):
		_camera_rig.follow_interrupted.connect(func(): set_follow_mode(""))
	_on_palette_changed(ColorManager.get_palette())
	_on_misreg_scale_changed(ColorManager.get_misreg_scale())
	_style_start_button_riso_v2()
	if start_button and not start_button.pressed.is_connected(_on_start_button_pressed):
		start_button.pressed.connect(_on_start_button_pressed)

	if not CommandProcessor.game_over.is_connected(_on_game_over):
		CommandProcessor.game_over.connect(_on_game_over)

	if AppState.use_mock:
		GameData.using_mock = true
		MockServer.process_mode = Node.PROCESS_MODE_INHERIT
		MockServer.build_mock_initial_game_state()
		MockServer.start()
		GameData.world_initialized.emit()
	else:
		GameData.using_mock = false
		if not ServerConnectionManager.raw_message_received.is_connected(ProtocolParser.handle):
			ServerConnectionManager.raw_message_received.connect(ProtocolParser.handle)
		if not ServerConnectionManager.connection_established.is_connected(_on_server_connection_established):
			ServerConnectionManager.connection_established.connect(_on_server_connection_established, CONNECT_ONE_SHOT)
		if not ProtocolParser.snapshot_ready.is_connected(_on_snapshot_ready):
			ProtocolParser.snapshot_ready.connect(_on_snapshot_ready, CONNECT_ONE_SHOT)
		if not ProtocolParser.event_received.is_connected(_on_server_event):
			ProtocolParser.event_received.connect(_on_server_event)
		# the initial RFC 4242 burst may already have arrived while the scene was switching
		ServerConnectionManager.flush_pending.call_deferred()

const CLOCK_ACTIVE_EVENTS: Array[String] = [
	"ppo", "pgt", "pdr", "pbc", "pex", "pic", "pie",
	"plv", "pfk", "eht", "pdi", "edi", "seg",
]

func _on_server_connection_established() -> void:
	print("[Main] Connection established - RFC 4242 dump incoming")

func _on_snapshot_ready() -> void:
	print("[Main] Snapshot ready - firing world_initialized")
	GameData.world_initialized.emit()

func _on_server_event(event_type: String, data: Dictionary) -> void:
	if event_type in CLOCK_ACTIVE_EVENTS:
		_server_clock_started = true
		if start_button.visible and (start_button.text == "Waiting..." or start_button.text == "START"):
			start_button.hide()   # clock-driven events are flowing: the server is running

	ConsoleManager.console_update_received.emit(data)
	CommandProcessor.process_rfc_event(event_type, data)
	SoundManager.play_event(event_type, data)

func _on_game_over(winner: String) -> void:
	_game_is_over = true
	if _game_paused:
		set_game_paused(false)
	if start_button:
		start_button.hide()
	SoundManager.trigger_game_over()
	_show_endgame_overlay(winner)

func _on_world_initialized() -> void:
	_camera_rig.initialize_for_map(GameData.map_size)
	if _ornament_layer and _ornament_layer.has_method("build_for_map"):
		_ornament_layer.build_for_map(GameData.map_size)
	if not AppState.use_mock:
		if _can_signal_local_server():
			start_button.text = "START"
			start_button.tooltip_text = "Click (or press SPACE) to send SIGUSR1 and start the server clock"
			start_button.disabled = false
			start_button.focus_mode = Control.FOCUS_NONE
			start_button.show()
		else:
			start_button.text = "Waiting..."
			start_button.tooltip_text = "The server is paused. Start it from the server terminal: ./run_scripts_windows/zappy.sh start"
			start_button.disabled = true
			start_button.show()

func _input(event: InputEvent) -> void:
	if not is_inside_tree() or not game_sub_viewport or not game_sub_viewport.is_inside_tree():
		return
	if not (event is InputEventMouse):
		return

	var is_scroll = (
		event is InputEventMouseButton and (
			event.button_index == MOUSE_BUTTON_WHEEL_UP or
			event.button_index == MOUSE_BUTTON_WHEEL_DOWN or
			event.button_index == MOUSE_BUTTON_WHEEL_LEFT or
			event.button_index == MOUSE_BUTTON_WHEEL_RIGHT
		)
	)

	var pp_offset := post_processing.global_position
	var compositor_pos: Vector2 = event.position - pp_offset

	if event is InputEventMouseButton and not is_scroll:
		var root_hovered := get_viewport().gui_get_hovered_control()
		# If a HUD overlay control (e.g. ColorDrawerOverlay swatch) is hovered, let root GUI handle it
		if root_hovered != null and root_hovered != post_processing:
			return
		# Check if an actual interactive Control inside Compositor (drawer button/slider or Pause Menu) is hovered
		var comp_hovered := compositor.gui_get_hovered_control() if compositor else null
		if comp_hovered != null:
			return
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if _hovered_cell != null:
				if _handle_frame_cell_click(_hovered_cell):
					SoundManager.play_ui_click()
				return
			if _pause_layer and _pause_layer.visible:
				var board_rect_comp := Rect2(Vector2(135, 135), Vector2(810, 810))
				if board_rect_comp.has_point(compositor_pos):
					SoundManager.play_ui_click()
					set_game_paused(false)
					return

	var game_offset := Vector2(135, 135)
	var local_event := event.xformed_by(Transform2D(0, -(pp_offset + game_offset)))

	if not (_pause_layer and _pause_layer.visible) and not (_endgame_card and _endgame_card.is_visible_in_tree()):
		game_sub_viewport.push_input(local_event)

	if event is InputEventMouseMotion:
		if _ornament_layer and _ornament_layer.has_method("set_cursor_pos"):
			_ornament_layer.set_cursor_pos(local_event.position)
		_do_picking_2d(compositor_pos)
		var board_rect := Rect2(Vector2.ZERO, Vector2(game_sub_viewport.size))
		if (_pause_layer and _pause_layer.visible) or (_endgame_card and _endgame_card.is_visible_in_tree()) or _hovered_cell != null or not _tooltips_enabled or not board_rect.has_point(local_event.position):
			_clear_3d_hover()
		else:
			_do_picking_3d(local_event.position)
		tooltips.update_mouse_position(compositor_pos)

func _do_picking_2d(compositor_pos: Vector2) -> void:
	var space2d: PhysicsDirectSpaceState2D
	var query: PhysicsPointQueryParameters2D
	var results: Array[Dictionary]
	
	# If a cell is already hovered, only check if the cursor is still inside it
	if _hovered_cell != null:
		space2d = compositor.find_world_2d().direct_space_state
		query = PhysicsPointQueryParameters2D.new()
		query.position = compositor_pos
		query.collide_with_areas = true
		query.collide_with_bodies = false
		results = space2d.intersect_point(query)

		var still_on_hovered := false
		for r in results:
			if r.collider == _hovered_cell:
				still_on_hovered = true
				break

		if not still_on_hovered:
			_hovered_cell.on_mouse_exited()
			_hovered_cell = null
			_update_hover_halftone_rect()
		return  # don't try to hover anything new this frame

	# Nothing hovered
	space2d = compositor.find_world_2d().direct_space_state
	query = PhysicsPointQueryParameters2D.new()
	query.position = compositor_pos
	query.collide_with_areas = true
	query.collide_with_bodies = false
	results = space2d.intersect_point(query)

	var hit_cell: FrameCellController = null
	for r in results:
		if r.collider is FrameCellController:
			hit_cell = r.collider
			break

	if hit_cell != _hovered_cell:
		if _hovered_cell:
			_hovered_cell.on_mouse_exited()
		_hovered_cell = hit_cell
		if _hovered_cell:
			_hovered_cell.on_mouse_entered()
		_update_hover_halftone_rect()

func set_tooltips_enabled(enabled: bool) -> void:
	_tooltips_enabled = enabled
	if not _tooltips_enabled:
		_clear_3d_hover()
		TooltipManager.hide_all()
	if _time_cell:
		_time_cell.sync_tooltips_state(_tooltips_enabled)
	print("[Tooltips] ", "Enabled" if _tooltips_enabled else "Disabled")

func set_game_paused(paused: bool) -> void:
	if _game_paused == paused:
		return
	if paused and _game_is_over:
		return
	_game_paused = paused
	_sync_server_sigusr1(_game_paused)

	var mode := Node.PROCESS_MODE_DISABLED if _game_paused else Node.PROCESS_MODE_INHERIT
	if AppState.use_mock and MockServer:
		MockServer.process_mode = mode
	var rm := get_node_or_null("ResourceManager")
	if rm:
		rm.process_mode = mode
	var pm := get_node_or_null("PlayerManager")
	if pm:
		pm.process_mode = mode
	if _time_cell:
		_time_cell.sync_pause_state(_game_paused)
	if _pause_layer:
		_pause_layer.visible = _game_paused
		if _game_paused:
			_clear_3d_hover()
			_refresh_pause_menu_labels()
	print("[Game] ", "Paused" if _game_paused else "Resumed")

func _setup_time_cell() -> void:
	_time_cell = get_node_or_null("PostProcessing/Compositor/FrameRoot/Bottom/Time") as FrameCellController
	if not _time_cell:
		return
	_time_cell.tooltips_toggled.connect(func(on: bool): set_tooltips_enabled(on))
	_time_cell.pause_toggled.connect(func(on: bool): set_game_paused(on))
	_time_cell.camera_reset_requested.connect(func():
		set_follow_mode("")
		if _camera_rig and _camera_rig.has_method("reset_view"):
			_camera_rig.reset_view()
	)
	_time_cell.follow_cycle_requested.connect(_cycle_follow_mode)
	_time_cell.sync_tooltips_state(_tooltips_enabled)
	_time_cell.sync_pause_state(_game_paused)

func _clear_3d_hover() -> void:
	var had_hover := (_hovered_tile != null or _hovered_player != null or _hovered_resource != null)
	if _hovered_tile != null:
		_hovered_tile.unhovered.emit(_hovered_tile.grid_pos)
		_hovered_tile = null
	if _hovered_player != null:
		_hovered_player.unhovered.emit(_hovered_player.get_player_id())
		_hovered_player = null
	if _hovered_resource != null:
		_hovered_resource = null
	if had_hover:
		TooltipManager.hide_all()

func _do_picking_3d(viewport_pos: Vector2) -> void:
	var camera := game_sub_viewport.get_camera_3d()
	if not camera:
		return
	
	var from := camera.project_ray_origin(viewport_pos)
	var to := from + camera.project_ray_normal(viewport_pos) * 1000.0
		
	var space := game_sub_viewport.find_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	
	var result := space.intersect_ray(query)
	
	var collider = result.get("collider") if result else null
	var next_tile: TileController = collider if (collider is TileController) else null
	var next_player: PlayerController = collider if (collider is PlayerController) else null
	var next_resource: Area3D = collider if (collider is Area3D and collider.has_meta("resource_type")) else null

	var prev_tile := _hovered_tile
	var prev_player := _hovered_player
	var prev_resource := _hovered_resource

	# 1. Unhover pass first so hide_all() never clobbers a newly hovered target
	if next_tile != prev_tile and prev_tile != null:
		prev_tile.unhovered.emit(prev_tile.grid_pos)
	if next_player != prev_player and prev_player != null:
		prev_player.unhovered.emit(prev_player.get_player_id())

	_hovered_tile = next_tile
	_hovered_player = next_player
	_hovered_resource = next_resource

	# 2. Hover pass second
	if next_tile != prev_tile and next_tile != null:
		next_tile.hovered.emit(next_tile.grid_pos)
	if next_player != prev_player and next_player != null:
		next_player.hovered.emit(next_player.get_player_id())
	if next_resource != prev_resource and next_resource != null:
		var r_pos: Vector2i = next_resource.get_meta("grid_pos")
		var r_type: String = str(next_resource.get_meta("resource_type"))
		TooltipManager.show_resource(r_pos, r_type)
	elif next_tile == null and next_player == null and next_resource == null:
		if prev_tile != null or prev_player != null or prev_resource != null:
			TooltipManager.hide_all()

func _setup_color_drawer() -> void:
	var hud := get_node_or_null("HUD")
	if not hud:
		return
	var script_res := load("res://scenes/ui/ColorDrawerOverlay.gd")
	if not script_res:
		return
	_color_drawer = Control.new()
	_color_drawer.set_script(script_res)
	_color_drawer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.add_child(_color_drawer)
	var colors_cell := get_node_or_null("PostProcessing/Compositor/FrameRoot/Bottom/Colors")
	if colors_cell and colors_cell.has_signal("color_slot_changed"):
		colors_cell.color_slot_changed.connect(func(slot_idx: int):
			_color_drawer.call("set_active_slot", slot_idx)
		)

func _sync_color_drawer_hover() -> void:
	if not _color_drawer:
		return
	if _hovered_cell != null and _hovered_cell.fixed_animation == "Colors":
		_color_drawer.call("set_active_slot", _hovered_cell.active_color_slot)
		# Wait a frame so VBoxContainer layout settles before reading tray rect
		call_deferred("_position_color_swatches")
	else:
		_color_drawer.call("hide_drawer")

func _position_color_swatches() -> void:
	if not _color_drawer or _hovered_cell == null or _hovered_cell.fixed_animation != "Colors":
		return
	var rect4: Vector4 = _hovered_cell.get_swatch_tray_rect_px()
	if rect4.z <= 0.5:
		return
	var pp_pos := post_processing.global_position
	var r := Rect2(pp_pos.x + rect4.x, pp_pos.y + rect4.y, rect4.z, rect4.w)
	_color_drawer.call("show_for_tray", r)
func _update_hover_halftone_rect() -> void:
	if not _shader:
		return
	if _hovered_cell != null:
		_shader.set_shader_parameter("ui_hover_rect_px", _hovered_cell.get_hovered_rect_px())
	else:
		_shader.set_shader_parameter("ui_hover_rect_px", Vector4.ZERO)
	_sync_color_drawer_hover()
	_sync_cross_highlight()

func _sync_cross_highlight() -> void:
	var pm := get_node_or_null("PlayerManager")
	var rm := get_node_or_null("ResourceManager")
	var wm := get_node_or_null("WorldRoot")

	if _hovered_cell != null and _hovered_cell.is_resource_cell():
		if rm and rm.has_method("set_highlight"):
			rm.set_highlight(_hovered_cell.fixed_animation, true)
		if pm and pm.has_method("set_highlight"):
			pm.set_highlight("", true)
		if wm and wm.has_method("set_board_dimmed"):
			wm.set_board_dimmed(true)
	elif _hovered_cell != null and _hovered_cell.is_player_cell():
		if pm and pm.has_method("set_highlight"):
			pm.set_highlight(_hovered_cell.fixed_animation, true)
		if rm and rm.has_method("set_highlight"):
			rm.set_highlight("", true)
		if wm and wm.has_method("set_board_dimmed"):
			wm.set_board_dimmed(true)
	else:
		if pm and pm.has_method("set_highlight"):
			pm.set_highlight("", false)
		if rm and rm.has_method("set_highlight"):
			rm.set_highlight("", false)
		if wm and wm.has_method("set_board_dimmed"):
			wm.set_board_dimmed(false)
	if _ornament_layer and _ornament_layer.has_method("set_dimmed"):
		var hl := _hovered_cell != null and (_hovered_cell.is_resource_cell() or _hovered_cell.is_player_cell())
		_ornament_layer.set_dimmed(hl)
	_update_board_halftone_pitch()

func _fetch_shader_material() -> void:
	_shader = post_processing.material
	if _shader:
		_shader.set_shader_parameter("ui_frame_pitch_px", 2.25)
		_shader.set_shader_parameter("ui_hover_pitch_px", 3.2)
		_shader.set_shader_parameter("ui_hover_rect_px", Vector4.ZERO)

func _on_ink_shimmer_changed(value: float) -> void:
	_shader.set_shader_parameter("boil_strength", clampf(value, 0.0, 1.0))

func _on_misreg_scale_changed(value: float) -> void:
	if _shader:
		_shader.set_shader_parameter("misreg_scale", value)
	
func _on_time_value_changed(value: int) -> void:
	if AppState.use_mock:
		MockServer.set_new_interval(TimeManager.interval_for(value))
	else:
		ServerConnectionManager.send_time_change_request(value)

func _exit_tree() -> void:
	if _server_paused_by_us:
		_sync_server_sigusr1(false)
	if CommandProcessor.game_over.is_connected(_on_game_over):
		CommandProcessor.game_over.disconnect(_on_game_over)
	if ServerConnectionManager.raw_message_received.is_connected(ProtocolParser.handle):
		ServerConnectionManager.raw_message_received.disconnect(ProtocolParser.handle)
	if ProtocolParser.event_received.is_connected(_on_server_event):
		ProtocolParser.event_received.disconnect(_on_server_event)

# --- Dev Capture Pipeline (F12) ---
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == KEY_F12:
		_capture_frame()
	elif event.keycode == KEY_F11:
		SoundManager.toggle_recording()
	elif event.keycode == KEY_C:
		if event.shift_pressed:
			ColorManager.prev_palette()
		else:
			ColorManager.next_palette()
	elif event.keycode == KEY_T:
		set_tooltips_enabled(not _tooltips_enabled)
	elif event.keycode == KEY_SPACE:
		if start_button and start_button.visible and not start_button.disabled and start_button.text == "START":
			_on_start_button_pressed()
		else:
			set_game_paused(not _game_paused)
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_ESCAPE:
		if _game_paused:
			set_game_paused(false)
			get_viewport().set_input_as_handled()
	elif event.keycode == KEY_P:
		ColorManager.set_auto_cycle(not ColorManager.auto_cycle_enabled)
	elif event.keycode == KEY_F:
		_cycle_follow_mode(-1 if event.shift_pressed else 1)
	elif event.keycode == KEY_M:
		SoundManager.toggle_mute()
	elif event.keycode == KEY_O:
		if event.shift_pressed:
			if _ornament_layer and _ornament_layer.has_method("reroll_seed"):
				_ornament_layer.reroll_seed()
		else:
			set_ornaments_enabled(not _ornaments_enabled)

func _capture_frame() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir_path := ProjectSettings.globalize_path("res://captures")
	DirAccess.make_dir_recursive_absolute(dir_path)

	var boil_val: float = 0.0
	if _shader != null:
		var p_val = _shader.get_shader_parameter("boil_strength")
		if p_val != null:
			boil_val = float(p_val)

	var sz := get_viewport().get_visible_rect().size
	var ts := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var pal_id: String = str(ColorManager.get_palette().get("id", "default"))
	var fname := "zappy_v2_%s_%dx%d_boil%.2f_%s.png" % [pal_id, int(sz.x), int(sz.y), boil_val, ts]
	var full_path := dir_path.path_join(fname)
	var err := img.save_png(full_path)
	if err == OK:
		print("[Capture] Saved: ", full_path)
	else:
		push_error("[Capture] Failed to save: " + full_path)

func _style_start_button_riso_v2() -> void:
	if not start_button:
		return
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://addons/riso_v2/riso_v2_2d.gdshader")
	mat.set_shader_parameter("ink0_coverage", 1.0)
	mat.set_shader_parameter("ink1_coverage", 1.0)
	mat.set_shader_parameter("ink2_coverage", 1.0)
	mat.set_shader_parameter("coverage_mode", 3) # DirectRGB
	start_button.material = mat

	var style_normal := StyleBoxFlat.new()
	style_normal.bg_color = Color(0.75, 0.80, 0.0, 1.0)     # Purple
	style_normal.border_color = Color(0.0, 0.0, 0.0, 1.0)   # Paper-white die-cut border
	style_normal.set_border_width_all(4)
	style_normal.set_corner_radius_all(8)
	style_normal.content_margin_left = 20.0
	style_normal.content_margin_right = 20.0
	style_normal.content_margin_top = 12.0
	style_normal.content_margin_bottom = 12.0

	var style_hover := style_normal.duplicate()
	style_hover.bg_color = Color(1.0, 0.0, 0.55, 1.0)       # Red-Coral on hover

	start_button.add_theme_stylebox_override("normal", style_normal)
	start_button.add_theme_stylebox_override("disabled", style_normal)
	start_button.add_theme_stylebox_override("focus", style_normal)
	start_button.add_theme_stylebox_override("hover", style_hover)
	start_button.add_theme_stylebox_override("pressed", style_hover)

	var zappy_font: Font = load("res://assets/fonts/ZappyDisplay-Regular.ttf")
	if zappy_font:
		start_button.add_theme_font_override("font", zappy_font)

	var paper_white := Color(0.0, 0.0, 0.0, 1.0)
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_disabled_color", "font_focus_color"]:
		start_button.add_theme_color_override(color_name, paper_white)

func _on_palette_changed(palette: Dictionary) -> void:
	if _shader == null:
		return
	_shader.set_shader_parameter("paper", palette["paper"])
	_shader.set_shader_parameter("ink0_color", palette["ink0"])
	_shader.set_shader_parameter("ink1_color", palette["ink1"])
	_shader.set_shader_parameter("ink2_color", palette["ink2"])
	var op: Vector3 = palette.get("opacities", Vector3(0.88, 0.87, 0.90))
	_shader.set_shader_parameter("ink0_opacity", op.x)
	_shader.set_shader_parameter("ink1_opacity", op.y)
	_shader.set_shader_parameter("ink2_opacity", op.z)

func _process(_delta: float) -> void:
	_update_camera_follow()
	_update_board_halftone_pitch()
	_revalidate_3d_hover_on_camera_move()
	_sync_soundscape_level()

func _revalidate_3d_hover_on_camera_move() -> void:
	if not game_sub_viewport:
		return
	var cam := game_sub_viewport.get_camera_3d()
	if not cam:
		return
	var cur := cam.global_transform
	if not cur.is_equal_approx(_last_cam_xform):
		_last_cam_xform = cur
		if _hovered_tile != null or _hovered_player != null or _hovered_resource != null:
			var pp_offset := post_processing.global_position
			var game_offset := Vector2(135, 135)
			var mouse_local := get_viewport().get_mouse_position() - (pp_offset + game_offset)
			var board_rect := Rect2(Vector2.ZERO, Vector2(game_sub_viewport.size))
			if _hovered_cell != null or not _tooltips_enabled or not board_rect.has_point(mouse_local):
				_clear_3d_hover()
			else:
				_do_picking_3d(mouse_local)


func _update_board_halftone_pitch() -> void:
	if not _shader:
		return
	var highlight_active := _hovered_cell != null and (_hovered_cell.is_resource_cell() or _hovered_cell.is_player_cell())
	var manual_pitch: float = ColorManager.get_dot_pitch_px()
	var pitch := 5.0
	if highlight_active:
		pitch = minf(manual_pitch, 2.5) if manual_pitch > 0.0 else 2.5
	elif manual_pitch > 0.0:
		pitch = manual_pitch
	else:
		var cam := game_sub_viewport.get_camera_3d()
		if cam and _camera_rig:
			var dist := cam.global_position.distance_to(_camera_rig.global_position)
			var t := clampf((dist - 8.0) / 30.0, 0.0, 1.0)
			pitch = lerpf(5.0, 2.5, t)
	_shader.set_shader_parameter("ink0_pitch_px", pitch)
	_shader.set_shader_parameter("ink1_pitch_px", pitch)
	_shader.set_shader_parameter("ink2_pitch_px", pitch)

func _handle_frame_cell_click(cell: FrameCellController) -> bool:
	if cell.is_player_cell():
		var pm := get_node_or_null("PlayerManager")
		var team_name: String = pm.get_team_name_for_mascot(cell.fixed_animation) if pm and pm.has_method("get_team_name_for_mascot") else ""
		if team_name.is_empty():
			if cell.fixed_animation == "Plusy":
				set_game_paused(not _game_paused)
				return true
			return false
		set_follow_mode("" if _follow_mode == team_name else team_name)
		cell.refresh_hover_stats()
		return true
	elif cell.is_number_cell:
		set_follow_mode("" if _follow_mode == "__LEADER__" else "__LEADER__")
		return true
	return false

func _cycle_follow_mode(step: int = 1) -> void:
	var options: Array[String] = ["", "__LEADER__"]
	for t_name in GameData.teams.keys():
		options.append(str(t_name))
	var idx := options.find(_follow_mode)
	set_follow_mode(options[posmod(idx + step, options.size())])

func set_follow_mode(mode: String) -> void:
	if _follow_mode == mode:
		return
	_follow_mode = mode
	FrameCellController.followed_team_name = mode
	var active := not _follow_mode.is_empty()
	if _camera_rig and _camera_rig.has_method("set_follow_active"):
		_camera_rig.set_follow_active(active, active)
	var label := "FOLLOW: OFF"
	if _follow_mode == "__LEADER__":
		label = "FOLLOW: LDR"
	elif active:
		label = "FLW: %s" % _follow_mode.to_upper().left(6)
	if _time_cell and _time_cell.has_method("sync_follow_state"):
		_time_cell.sync_follow_state(label, active)
	print("[Camera] ", label)

func _update_camera_follow() -> void:
	if _follow_mode.is_empty() or not _camera_rig:
		return
	var pm := get_node_or_null("PlayerManager")
	if not pm or not pm.has_method("get_leader_player_id"):
		return
	var team_filter := "" if _follow_mode == "__LEADER__" else _follow_mode
	var pid: int = pm.get_leader_player_id(team_filter)
	if pid == -1:
		set_follow_mode("")
		return
	var scene: Node3D = pm.get_player_scene(pid)
	if scene:
		_camera_rig.focus_on(scene.global_position)

func _setup_ornament_layer() -> void:
	if not game_sub_viewport:
		return
	var script_res := load("res://scenes/main/OrnamentManager.gd")
	if not script_res:
		return
	_ornament_layer = Node3D.new()
	_ornament_layer.name = "OrnamentManager"
	_ornament_layer.set_script(script_res)
	game_sub_viewport.add_child(_ornament_layer)
	_ornament_layer.visible = _ornaments_enabled

func set_ornaments_enabled(enabled: bool) -> void:
	_ornaments_enabled = enabled
	if _ornament_layer:
		_ornament_layer.visible = _ornaments_enabled
	print("[Ornaments] ", "Enabled" if _ornaments_enabled else "Disabled")

func _sync_soundscape_level() -> void:
	var max_lvl := 1
	for p in GameData.players.values():
		if p.level > max_lvl:
			max_lvl = p.level
	SoundManager.set_leading_level(max_lvl)

# -----------------------------------------------------------------------------
# PAUSE MENU OVERLAY & LINUX SIGUSR1 SERVER CLOCK TOGGLE
# -----------------------------------------------------------------------------
func _can_signal_local_server() -> bool:
	if AppState.use_mock or OS.get_name() != "Linux":
		return false
	var host := AppState.server_ip.strip_edges().to_lower()
	return host in ["localhost", "127.0.0.1", "::1", "0.0.0.0"]

func _on_start_button_pressed() -> void:
	if _server_clock_started or not _can_signal_local_server():
		return
	SoundManager.play_ui_click()
	var pattern := "(^|/)zappy( .*)? -p %d( |$)" % AppState.server_port
	var rc := OS.execute("pkill", ["-USR1", "-f", pattern])
	if rc == 0:
		_server_clock_started = true
		_server_paused_by_us = false
		start_button.hide()
		print("[Start] Sent initial SIGUSR1 to local server (port %d) -> STARTED" % AppState.server_port)
	else:
		push_warning("[Start] pkill -USR1 returned %d for pattern '%s'" % [rc, pattern])

func _sync_server_sigusr1(want_paused: bool) -> void:
	if AppState.use_mock or _game_is_over:
		return
	if OS.get_name() != "Linux":
		return
	var host := AppState.server_ip.strip_edges().to_lower()
	if not (host in ["localhost", "127.0.0.1", "::1", "0.0.0.0"]):
		return
	if not _server_clock_started:
		return
	if want_paused == _server_paused_by_us:
		return
	var pattern := "(^|/)zappy( .*)? -p %d( |$)" % AppState.server_port
	var rc := OS.execute("pkill", ["-USR1", "-f", pattern])
	if rc == 0:
		_server_paused_by_us = want_paused
		print("[Pause] Sent SIGUSR1 to local server (port %d) -> %s" % [AppState.server_port, "PAUSED" if want_paused else "RESUMED"])
	else:
		push_warning("[Pause] pkill -USR1 returned %d for pattern '%s'" % [rc, pattern])

func _make_pause_riso_btn(txt_label: String, font_bold: Font, mat_direct: Material, primary: bool) -> Button:
	var b := Button.new()
	b.text = txt_label
	b.focus_mode = Control.FOCUS_NONE
	b.material = mat_direct
	if font_bold:
		b.add_theme_font_override("font", font_bold)
	b.add_theme_font_size_override("font_size", 14)

	var c_ink := Color(PAUSE_COV_INK.x, PAUSE_COV_INK.y, PAUSE_COV_INK.z, 1.0)
	var c_accent := Color(PAUSE_COV_ACCENT.x, PAUSE_COV_ACCENT.y, PAUSE_COV_ACCENT.z, 1.0)
	var c_hover := Color(PAUSE_COV_HOVER.x, PAUSE_COV_HOVER.y, PAUSE_COV_HOVER.z, 1.0)
	var c_paper := Color(0.0, 0.0, 0.0, 1.0)

	var sb_norm := StyleBoxFlat.new()
	sb_norm.bg_color = c_accent if primary else c_paper
	sb_norm.border_color = c_ink
	sb_norm.set_border_width_all(2)
	sb_norm.set_content_margin_all(5)
	sb_norm.shadow_color = c_ink
	sb_norm.shadow_size = 1
	sb_norm.shadow_offset = Vector2(4.0, 4.0)

	var sb_hover := StyleBoxFlat.new()
	sb_hover.bg_color = c_hover
	sb_hover.border_color = c_ink
	sb_hover.set_border_width_all(2)
	sb_hover.set_content_margin_all(5)
	sb_hover.shadow_color = c_ink
	sb_hover.shadow_size = 1
	sb_hover.shadow_offset = Vector2(4.0, 4.0)

	var sb_pressed := StyleBoxFlat.new()
	sb_pressed.bg_color = c_ink
	sb_pressed.border_color = c_ink
	sb_pressed.set_border_width_all(2)
	sb_pressed.set_content_margin_all(5)

	b.add_theme_stylebox_override("normal", sb_norm)
	b.add_theme_stylebox_override("hover", sb_hover)
	b.add_theme_stylebox_override("pressed", sb_pressed)
	b.add_theme_stylebox_override("disabled", sb_norm)
	b.add_theme_color_override("font_color", c_ink)
	b.add_theme_color_override("font_hover_color", c_paper)
	b.add_theme_color_override("font_pressed_color", c_accent if primary else c_paper)
	b.add_theme_color_override("font_disabled_color", c_ink)

	b.mouse_entered.connect(func(): SoundManager.play_ui_hover())
	b.pressed.connect(func(): SoundManager.play_ui_click())
	return b

func _setup_pause_menu() -> void:
	if not compositor:
		return
	var font_bold: Font = load("res://assets/fonts/JetBrainsMono-ExtraBold.ttf")
	var font_med: Font = load("res://assets/fonts/JetBrainsMono-Medium.ttf")

	var mat_direct := ShaderMaterial.new()
	mat_direct.shader = RISO_2D_SHADER
	mat_direct.set_shader_parameter("ink0_coverage", 1.0)
	mat_direct.set_shader_parameter("ink1_coverage", 1.0)
	mat_direct.set_shader_parameter("ink2_coverage", 1.0)
	mat_direct.set_shader_parameter("coverage_mode", 3) # DirectRGB

	var c_ink := Color(PAUSE_COV_INK.x, PAUSE_COV_INK.y, PAUSE_COV_INK.z, 1.0)
	var c_accent := Color(PAUSE_COV_ACCENT.x, PAUSE_COV_ACCENT.y, PAUSE_COV_ACCENT.z, 1.0)
	var c_paper := Color(0.0, 0.0, 0.0, 1.0)

	# Confine overlay to the 810x810 inner board rect so outer frame drawers stay interactive
	_pause_layer = Control.new()
	_pause_layer.name = "PauseOverlay"
	_pause_layer.visible = false
	_pause_layer.position = Vector2(135.0, 135.0)
	_pause_layer.size = Vector2(810.0, 810.0)
	_pause_layer.z_index = 15
	_pause_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	compositor.add_child(_pause_layer)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_layer.add_child(center)

	_pause_card = PanelContainer.new()
	_pause_card.custom_minimum_size = Vector2(390.0, 0.0)
	_pause_card.material = mat_direct
	var card_sb := StyleBoxFlat.new()
	card_sb.bg_color = c_paper
	card_sb.border_color = c_ink
	card_sb.set_border_width_all(3)
	card_sb.set_content_margin_all(0)
	card_sb.shadow_color = c_ink
	card_sb.shadow_size = 1
	card_sb.shadow_offset = Vector2(6.0, 6.0)
	_pause_card.add_theme_stylebox_override("panel", card_sb)
	center.add_child(_pause_card)

	var outer_vb := VBoxContainer.new()
	outer_vb.add_theme_constant_override("separation", 0)
	_pause_card.add_child(outer_vb)

	# Header bar: GAME PAUSED + [ X ]
	var hdr_panel := PanelContainer.new()
	hdr_panel.material = mat_direct
	var hdr_sb := StyleBoxFlat.new()
	hdr_sb.bg_color = c_ink
	hdr_sb.set_content_margin_all(10)
	hdr_panel.add_theme_stylebox_override("panel", hdr_sb)
	outer_vb.add_child(hdr_panel)

	var hdr_row := HBoxContainer.new()
	hdr_panel.add_child(hdr_row)

	var title_lbl := Label.new()
	title_lbl.text = "GAME PAUSED"
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_lbl.material = mat_direct
	if font_bold:
		title_lbl.add_theme_font_override("font", font_bold)
	title_lbl.add_theme_font_size_override("font_size", 16)
	title_lbl.add_theme_color_override("font_color", c_accent)
	hdr_row.add_child(title_lbl)

	var close_btn := _make_pause_riso_btn("X", font_bold, mat_direct, true)
	close_btn.custom_minimum_size = Vector2(32.0, 28.0)
	close_btn.add_theme_font_size_override("font_size", 13)
	close_btn.pressed.connect(func(): set_game_paused(false))
	hdr_row.add_child(close_btn)

	var body_margin := MarginContainer.new()
	body_margin.add_theme_constant_override("margin_left", 18)
	body_margin.add_theme_constant_override("margin_right", 18)
	body_margin.add_theme_constant_override("margin_top", 16)
	body_margin.add_theme_constant_override("margin_bottom", 18)
	outer_vb.add_child(body_margin)

	var body_vb := VBoxContainer.new()
	body_vb.add_theme_constant_override("separation", 10)
	body_margin.add_child(body_vb)

	# 1. Primary RESUME button
	var resume_btn := _make_pause_riso_btn("RESUME  [SPACE / ESC]", font_bold, mat_direct, true)
	resume_btn.custom_minimum_size = Vector2(0.0, 44.0)
	resume_btn.add_theme_font_size_override("font_size", 15)
	resume_btn.pressed.connect(func(): set_game_paused(false))
	body_vb.add_child(resume_btn)

	# 2. Palette stepper row
	var pal_row := HBoxContainer.new()
	pal_row.add_theme_constant_override("separation", 8)
	body_vb.add_child(pal_row)

	var pal_tag := Label.new()
	pal_tag.text = "PALETTE"
	pal_tag.custom_minimum_size = Vector2(92.0, 36.0)
	pal_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pal_tag.material = mat_direct
	if font_bold:
		pal_tag.add_theme_font_override("font", font_bold)
	pal_tag.add_theme_font_size_override("font_size", 13)
	pal_tag.add_theme_color_override("font_color", c_ink)
	pal_row.add_child(pal_tag)

	var prev_pal := _make_pause_riso_btn("<", font_bold, mat_direct, false)
	prev_pal.custom_minimum_size = Vector2(36.0, 36.0)
	prev_pal.pressed.connect(func(): ColorManager.prev_palette())
	pal_row.add_child(prev_pal)

	_pause_pal_lbl = Label.new()
	_pause_pal_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pause_pal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_pal_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pause_pal_lbl.material = mat_direct
	if font_med:
		_pause_pal_lbl.add_theme_font_override("font", font_med)
	_pause_pal_lbl.add_theme_font_size_override("font_size", 13)
	_pause_pal_lbl.add_theme_color_override("font_color", c_ink)
	pal_row.add_child(_pause_pal_lbl)

	var next_pal := _make_pause_riso_btn(">", font_bold, mat_direct, false)
	next_pal.custom_minimum_size = Vector2(36.0, 36.0)
	next_pal.pressed.connect(func(): ColorManager.next_palette())
	pal_row.add_child(next_pal)

	# 3. Audio mute row
	var aud_row := HBoxContainer.new()
	aud_row.add_theme_constant_override("separation", 8)
	body_vb.add_child(aud_row)

	var aud_tag := Label.new()
	aud_tag.text = "AUDIO"
	aud_tag.custom_minimum_size = Vector2(92.0, 36.0)
	aud_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	aud_tag.material = mat_direct
	if font_bold:
		aud_tag.add_theme_font_override("font", font_bold)
	aud_tag.add_theme_font_size_override("font_size", 13)
	aud_tag.add_theme_color_override("font_color", c_ink)
	aud_row.add_child(aud_tag)

	_pause_audio_btn = _make_pause_riso_btn("ON  [M]", font_bold, mat_direct, false)
	_pause_audio_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pause_audio_btn.custom_minimum_size = Vector2(0.0, 36.0)
	_pause_audio_btn.pressed.connect(func():
		SoundManager.toggle_mute()
		_refresh_pause_menu_labels()
	)
	aud_row.add_child(_pause_audio_btn)

	# 4. Display mode row
	var dsp_row := HBoxContainer.new()
	dsp_row.add_theme_constant_override("separation", 8)
	body_vb.add_child(dsp_row)

	var dsp_tag := Label.new()
	dsp_tag.text = "DISPLAY"
	dsp_tag.custom_minimum_size = Vector2(92.0, 36.0)
	dsp_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dsp_tag.material = mat_direct
	if font_bold:
		dsp_tag.add_theme_font_override("font", font_bold)
	dsp_tag.add_theme_font_size_override("font_size", 13)
	dsp_tag.add_theme_color_override("font_color", c_ink)
	dsp_row.add_child(dsp_tag)

	_pause_display_btn = _make_pause_riso_btn("WINDOWED", font_bold, mat_direct, false)
	_pause_display_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pause_display_btn.custom_minimum_size = Vector2(0.0, 36.0)
	_pause_display_btn.pressed.connect(func():
		var is_fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		_set_fullscreen_pillarboxed_ingame(not is_fs)
		_refresh_pause_menu_labels()
	)
	dsp_row.add_child(_pause_display_btn)

	var sep := Control.new()
	sep.custom_minimum_size = Vector2(0.0, 4.0)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body_vb.add_child(sep)

	# 5. Bottom navigation row: MAIN MENU | QUIT
	var nav_row := HBoxContainer.new()
	nav_row.add_theme_constant_override("separation", 10)
	body_vb.add_child(nav_row)

	var menu_btn := _make_pause_riso_btn("MAIN MENU", font_bold, mat_direct, false)
	menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_btn.custom_minimum_size = Vector2(0.0, 40.0)
	menu_btn.pressed.connect(_return_to_title_screen)
	nav_row.add_child(menu_btn)

	var quit_btn := _make_pause_riso_btn("QUIT", font_bold, mat_direct, false)
	quit_btn.custom_minimum_size = Vector2(110.0, 40.0)
	quit_btn.pressed.connect(_quit_from_game)
	nav_row.add_child(quit_btn)

	ColorManager.palette_changed.connect(func(_p: Dictionary): _refresh_pause_menu_labels())
	SoundManager.mute_changed.connect(func(_m: bool): _refresh_pause_menu_labels())
	_refresh_pause_menu_labels()

func _refresh_pause_menu_labels() -> void:
	if _pause_pal_lbl:
		var pal := ColorManager.get_palette()
		_pause_pal_lbl.text = str(pal.get("name", "PALETTE")).to_upper()
	if _pause_audio_btn:
		_pause_audio_btn.text = "MUTED  [M]" if SoundManager.is_muted else "ON  [M]"
	if _pause_display_btn:
		var is_fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		_pause_display_btn.text = "FULLSCREEN" if is_fs else "WINDOWED"

func _set_fullscreen_pillarboxed_ingame(enable: bool) -> void:
	var root := get_tree().root
	RenderingServer.set_default_clear_color(Color.BLACK if enable else Color(0.06, 0.06, 0.06, 1.0))
	if enable:
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		root.content_scale_size = Vector2i(1080, 1080)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		root.content_scale_size = Vector2i(1080, 1080)

func _reset_session_state() -> void:
	if _server_paused_by_us:
		_sync_server_sigusr1(false)
	_game_paused = false
	if MockServer:
		MockServer.stop()
		MockServer.process_mode = Node.PROCESS_MODE_INHERIT
	ServerConnectionManager.disconnect_from_server()
	ProtocolParser.reset()
	TooltipManager.hide_all()
	FrameCellController.followed_team_name = ""
	GameData.tiles.clear()
	GameData.players.clear()
	GameData.eggs.clear()
	GameData.teams.clear()
	GameData.leader_team = ""
	GameData.leading_level = 0
	SoundManager.reset_soundscape()

func _return_to_title_screen() -> void:
	_reset_session_state()
	get_tree().change_scene_to_file(TITLE_SCENE)

func _quit_from_game() -> void:
	if _server_paused_by_us:
		_sync_server_sigusr1(false)
	get_tree().quit()

# -----------------------------------------------------------------------------
# ENDGAME VICTORY OVERLAY
# -----------------------------------------------------------------------------
func _setup_endgame_overlay() -> void:
	if not compositor:
		return
	var font_display: Font = load("res://assets/fonts/ZappyDisplay-Black.ttf")
	var font_bold: Font = load("res://assets/fonts/JetBrainsMono-ExtraBold.ttf")
	var font_med: Font = load("res://assets/fonts/JetBrainsMono-Medium.ttf")

	var mat_direct := ShaderMaterial.new()
	mat_direct.shader = RISO_2D_SHADER
	mat_direct.set_shader_parameter("ink0_coverage", 1.0)
	mat_direct.set_shader_parameter("ink1_coverage", 1.0)
	mat_direct.set_shader_parameter("ink2_coverage", 1.0)
	mat_direct.set_shader_parameter("coverage_mode", 3) # DirectRGB

	var c_ink := Color(PAUSE_COV_INK.x, PAUSE_COV_INK.y, PAUSE_COV_INK.z, 1.0)
	var c_accent := Color(PAUSE_COV_ACCENT.x, PAUSE_COV_ACCENT.y, PAUSE_COV_ACCENT.z, 1.0)
	var c_paper := Color(0.0, 0.0, 0.0, 1.0)

	_endgame_layer = Control.new()
	_endgame_layer.name = "EndgameOverlay"
	_endgame_layer.visible = false
	_endgame_layer.position = Vector2(135.0, 135.0)
	_endgame_layer.size = Vector2(810.0, 810.0)
	_endgame_layer.z_index = 25
	_endgame_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	compositor.add_child(_endgame_layer)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_endgame_layer.add_child(center)

	_endgame_card = PanelContainer.new()
	_endgame_card.custom_minimum_size = Vector2(640.0, 0.0)
	_endgame_card.material = mat_direct
	var card_sb := StyleBoxFlat.new()
	card_sb.bg_color = c_paper
	card_sb.border_color = c_ink
	card_sb.set_border_width_all(3)
	card_sb.set_content_margin_all(0)
	card_sb.shadow_color = c_ink
	card_sb.shadow_size = 1
	card_sb.shadow_offset = Vector2(6.0, 6.0)
	_endgame_card.add_theme_stylebox_override("panel", card_sb)
	center.add_child(_endgame_card)

	var outer_vb := VBoxContainer.new()
	outer_vb.add_theme_constant_override("separation", 0)
	_endgame_card.add_child(outer_vb)

	# --- TOP HEADER: Centered Game Finished Banner + Spectate [ X ] ---
	var hdr_panel := PanelContainer.new()
	hdr_panel.material = mat_direct
	var hdr_sb := StyleBoxFlat.new()
	hdr_sb.bg_color = c_ink
	hdr_sb.set_content_margin_all(12)
	hdr_panel.add_theme_stylebox_override("panel", hdr_sb)
	outer_vb.add_child(hdr_panel)

	var hdr_row := HBoxContainer.new()
	hdr_panel.add_child(hdr_row)

	var hdr_spacer := Control.new()
	hdr_spacer.custom_minimum_size = Vector2(32.0, 28.0)
	hdr_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr_row.add_child(hdr_spacer)

	var title_lbl := Label.new()
	title_lbl.text = "ASCENSION COMPLETE!"
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_lbl.material = mat_direct
	if font_display:
		title_lbl.add_theme_font_override("font", font_display)
	elif font_bold:
		title_lbl.add_theme_font_override("font", font_bold)
	title_lbl.add_theme_font_size_override("font_size", 28)
	title_lbl.add_theme_color_override("font_color", c_accent)
	hdr_row.add_child(title_lbl)

	var close_btn := _make_pause_riso_btn("X", font_bold, mat_direct, true)
	close_btn.custom_minimum_size = Vector2(32.0, 28.0)
	close_btn.add_theme_font_size_override("font_size", 13)
	close_btn.pressed.connect(func(): _set_endgame_spectate(true))
	hdr_row.add_child(close_btn)

	# --- BODY MARGIN ---
	var body_margin := MarginContainer.new()
	body_margin.add_theme_constant_override("margin_left", 18)
	body_margin.add_theme_constant_override("margin_right", 18)
	body_margin.add_theme_constant_override("margin_top", 16)
	body_margin.add_theme_constant_override("margin_bottom", 18)
	outer_vb.add_child(body_margin)

	var body_vb := VBoxContainer.new()
	body_vb.add_theme_constant_override("separation", 14)
	body_margin.add_child(body_vb)

	# --- MIDDLE TWO-COLUMN SPLIT: Left = Winner + Mascot | Right = Rankings + Stats ---
	var mid_row := HBoxContainer.new()
	mid_row.add_theme_constant_override("separation", 10)
	body_vb.add_child(mid_row)

	# Left Winner Spotlight (open on paper, aligned to SPECTATE BOARD column)
	var win_vb := VBoxContainer.new()
	win_vb.custom_minimum_size = Vector2(237.0, 272.0)
	win_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	win_vb.add_theme_constant_override("separation", 8)
	mid_row.add_child(win_vb)

	var win_tag := Label.new()
	win_tag.text = "WINNING TEAM"
	win_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	win_tag.material = mat_direct
	if font_bold:
		win_tag.add_theme_font_override("font", font_bold)
	win_tag.add_theme_font_size_override("font_size", 12)
	win_tag.add_theme_color_override("font_color", c_ink)
	win_vb.add_child(win_tag)

	_endgame_mascot_holder = Control.new()
	_endgame_mascot_holder.custom_minimum_size = Vector2(160.0, 160.0)
	_endgame_mascot_holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_endgame_mascot_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	win_vb.add_child(_endgame_mascot_holder)

	_endgame_winner_lbl = Label.new()
	_endgame_winner_lbl.text = "TEAM"
	_endgame_winner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_endgame_winner_lbl.material = mat_direct
	if font_display:
		_endgame_winner_lbl.add_theme_font_override("font", font_display)
	elif font_bold:
		_endgame_winner_lbl.add_theme_font_override("font", font_bold)
	_endgame_winner_lbl.add_theme_font_size_override("font_size", 26)
	_endgame_winner_lbl.add_theme_color_override("font_color", c_ink)
	win_vb.add_child(_endgame_winner_lbl)

	_endgame_winner_sub_lbl = Label.new()
	_endgame_winner_sub_lbl.text = "LVL 8"
	_endgame_winner_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_endgame_winner_sub_lbl.material = mat_direct
	if font_bold:
		_endgame_winner_sub_lbl.add_theme_font_override("font", font_bold)
	_endgame_winner_sub_lbl.add_theme_font_size_override("font_size", 12)
	_endgame_winner_sub_lbl.add_theme_color_override("font_color", c_ink)
	win_vb.add_child(_endgame_winner_sub_lbl)

	# Right Column: Team Rankings + Match Stats
	var right_vb := VBoxContainer.new()
	right_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vb.add_theme_constant_override("separation", 8)
	mid_row.add_child(right_vb)

	var rank_hdr := Label.new()
	rank_hdr.text = "── TEAM RANKINGS ──"
	rank_hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rank_hdr.material = mat_direct
	if font_bold:
		rank_hdr.add_theme_font_override("font", font_bold)
	rank_hdr.add_theme_font_size_override("font_size", 14)
	rank_hdr.add_theme_color_override("font_color", c_ink)
	right_vb.add_child(rank_hdr)

	_endgame_rankings_vb = VBoxContainer.new()
	_endgame_rankings_vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_endgame_rankings_vb.add_theme_constant_override("separation", 4)
	right_vb.add_child(_endgame_rankings_vb)

	var stats_panel := PanelContainer.new()
	stats_panel.material = mat_direct
	var stats_sb := StyleBoxFlat.new()
	stats_sb.bg_color = c_paper
	stats_sb.border_color = c_ink
	stats_sb.set_border_width_all(2)
	stats_sb.set_content_margin_all(8)
	stats_panel.add_theme_stylebox_override("panel", stats_sb)
	right_vb.add_child(stats_panel)

	_endgame_stats_lbl = Label.new()
	_endgame_stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_endgame_stats_lbl.material = mat_direct
	if font_med:
		_endgame_stats_lbl.add_theme_font_override("font", font_med)
	_endgame_stats_lbl.add_theme_font_size_override("font_size", 12)
	_endgame_stats_lbl.add_theme_color_override("font_color", c_ink)
	stats_panel.add_child(_endgame_stats_lbl)

	# --- BOTTOM ACTION BUTTONS ---
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	body_vb.add_child(btn_row)

	var spectate_btn := _make_pause_riso_btn("SPECTATE BOARD", font_bold, mat_direct, false)
	spectate_btn.custom_minimum_size = Vector2(237.0, 42.0)
	spectate_btn.pressed.connect(func(): _set_endgame_spectate(true))
	btn_row.add_child(spectate_btn)

	var menu_btn := _make_pause_riso_btn("MAIN MENU", font_bold, mat_direct, false)
	menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_btn.custom_minimum_size = Vector2(0.0, 42.0)
	menu_btn.pressed.connect(_return_to_title_screen)
	btn_row.add_child(menu_btn)

	var quit_btn := _make_pause_riso_btn("QUIT", font_bold, mat_direct, false)
	quit_btn.custom_minimum_size = Vector2(110.0, 42.0)
	quit_btn.pressed.connect(_quit_from_game)
	btn_row.add_child(quit_btn)

	# Floating pill to reopen the Victory Card while spectating
	_endgame_reopen_btn = _make_pause_riso_btn("SHOW RESULTS", font_bold, mat_direct, true)
	_endgame_reopen_btn.visible = false
	_endgame_reopen_btn.size = Vector2(180.0, 40.0)
	_endgame_reopen_btn.position = Vector2((810.0 - 180.0) * 0.5, 810.0 - 56.0)
	_endgame_reopen_btn.pressed.connect(func(): _set_endgame_spectate(false))
	_endgame_layer.add_child(_endgame_reopen_btn)

func _set_endgame_spectate(spectating: bool) -> void:
	if _endgame_card:
		_endgame_card.visible = not spectating
	if _endgame_reopen_btn:
		_endgame_reopen_btn.visible = spectating

func _resolve_mascot_name_for_team(team_name: String) -> String:
	var mascots := ["Piry", "Cuby", "Bally", "Octy", "Cily", "Plusy"]
	var pm := get_node_or_null("PlayerManager")
	if pm and pm.has_method("get_team_name_for_mascot"):
		for m in mascots:
			if str(pm.get_team_name_for_mascot(m)) == team_name:
				return m
	for m in mascots:
		if team_name.to_lower() == m.to_lower():
			return m
	var keys := GameData.teams.keys()
	var idx := keys.find(team_name)
	if idx >= 0 and idx < mascots.size():
		return mascots[idx]
	return "Piry"

func _populate_endgame_mascot(team_name: String) -> void:
	if not _endgame_mascot_holder:
		return
	for c in _endgame_mascot_holder.get_children():
		c.queue_free()

	var mascot_name := _resolve_mascot_name_for_team(team_name)
	var cell_node := get_node_or_null("PostProcessing/Compositor/FrameRoot/Left/%s" % mascot_name)
	var src_anim: AnimatedSprite2D = null
	if cell_node:
		src_anim = cell_node.get_node_or_null("Animations/%s" % mascot_name) as AnimatedSprite2D
		if src_anim == null:
			var anims := cell_node.get_node_or_null("Animations")
			if anims:
				for ch in anims.get_children():
					if ch is AnimatedSprite2D and ch.visible:
						src_anim = ch
						break

	if src_anim == null:
		return

	var spr := AnimatedSprite2D.new()
	spr.sprite_frames = src_anim.sprite_frames
	spr.animation = src_anim.animation
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.material = src_anim.material
	# Keep regular mascot width (~148px) and let the holder/card grow vertically for tall mascots (Cily)
	var target_w := 148.0
	var max_h := 450.0
	var fit_scale := 0.145
	var holder_h := 160.0
	if spr.sprite_frames and spr.sprite_frames.has_animation(spr.animation):
		var frame_tex := spr.sprite_frames.get_frame_texture(spr.animation, 0)
		if frame_tex:
			var tsz := frame_tex.get_size()
			if tsz.x > 0.0 and tsz.y > 0.0:
				fit_scale = minf(target_w / tsz.x, max_h / tsz.y)
				holder_h = maxf(160.0, ceil(tsz.y * fit_scale) + 12.0)
	_endgame_mascot_holder.custom_minimum_size = Vector2(160.0, holder_h)
	spr.position = Vector2(80.0, holder_h * 0.5)
	spr.scale = Vector2(fit_scale, fit_scale)
	spr.play()
	_endgame_mascot_holder.add_child(spr)

func _show_endgame_overlay(winner: String) -> void:
	if not _endgame_layer:
		return
	_clear_3d_hover()

	var font_bold: Font = load("res://assets/fonts/JetBrainsMono-ExtraBold.ttf")
	var font_med: Font = load("res://assets/fonts/JetBrainsMono-Medium.ttf")
	var mat_direct := ShaderMaterial.new()
	mat_direct.shader = RISO_2D_SHADER
	mat_direct.set_shader_parameter("ink0_coverage", 1.0)
	mat_direct.set_shader_parameter("ink1_coverage", 1.0)
	mat_direct.set_shader_parameter("ink2_coverage", 1.0)
	mat_direct.set_shader_parameter("coverage_mode", 3)
	var c_ink := Color(PAUSE_COV_INK.x, PAUSE_COV_INK.y, PAUSE_COV_INK.z, 1.0)
	var c_accent := Color(PAUSE_COV_ACCENT.x, PAUSE_COV_ACCENT.y, PAUSE_COV_ACCENT.z, 1.0)

	# Aggregate per-team stats
	var team_stats: Array[Dictionary] = []
	var all_teams: Dictionary = {}
	for t_key in GameData.teams.keys():
		all_teams[str(t_key)] = true
	if not winner.is_empty():
		all_teams[winner] = true

	var total_alive := 0
	var total_food := 0
	var total_stones := 0

	for t_name in all_teams.keys():
		var alive := 0
		var max_lvl := 0
		var food := 0
		var stones := 0
		for pl in GameData.players.values():
			if str(pl.team) == t_name:
				alive += 1
				max_lvl = maxi(max_lvl, int(pl.level))
				food += int(pl.inventory.get("nourriture", 0))
				for r_name in GameConfig.RESOURCE_NAMES:
					if r_name != "nourriture":
						stones += int(pl.inventory.get(r_name, 0))
		total_alive += alive
		total_food += food
		total_stones += stones
		team_stats.append({
			"name": t_name,
			"is_winner": (t_name == winner),
			"alive": alive,
			"max_lvl": max_lvl,
			"food": food,
			"stones": stones,
		})

	team_stats.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["is_winner"] != b["is_winner"]:
			return a["is_winner"]
		if int(a["max_lvl"]) != int(b["max_lvl"]):
			return int(a["max_lvl"]) > int(b["max_lvl"])
		if int(a["alive"]) != int(b["alive"]):
			return int(a["alive"]) > int(b["alive"])
		return (int(a["stones"]) + int(a["food"])) > (int(b["stones"]) + int(b["food"]))
	)

	# Populate left Winner Spotlight
	_endgame_winner_lbl.text = winner.to_upper() if not winner.is_empty() else "VICTORY"
	var win_alive := 0
	var win_lvl := 8
	for st in team_stats:
		if st["is_winner"]:
			win_alive = int(st["alive"])
			win_lvl = maxi(int(st["max_lvl"]), 8)
			break
	_endgame_winner_sub_lbl.text = "LVL %d  •  %d ALIVE" % [win_lvl, win_alive]
	_populate_endgame_mascot(winner)

	# Populate right Team Rankings table
	for c in _endgame_rankings_vb.get_children():
		c.queue_free()

	var header_lbl := Label.new()
	header_lbl.text = " #  TEAM        LVL  ALV  FOOD  STN"
	header_lbl.material = mat_direct
	if font_bold:
		header_lbl.add_theme_font_override("font", font_bold)
	header_lbl.add_theme_font_size_override("font_size", 12)
	header_lbl.add_theme_color_override("font_color", c_ink)
	_endgame_rankings_vb.add_child(header_lbl)

	for i in range(team_stats.size()):
		var st: Dictionary = team_stats[i]
		var t_short: String = str(st["name"]).to_upper().left(10).rpad(10)
		var row_txt := "%2d  %s  %2d   %2d   %4d  %3d" % [
			i + 1, t_short, int(st["max_lvl"]), int(st["alive"]), int(st["food"]), int(st["stones"])
		]
		var row_panel := PanelContainer.new()
		row_panel.material = mat_direct
		var rsb := StyleBoxFlat.new()
		rsb.bg_color = c_accent if st["is_winner"] else Color(0.0, 0.0, 0.0, 0.0)
		rsb.set_content_margin_all(3)
		row_panel.add_theme_stylebox_override("panel", rsb)

		var r_lbl := Label.new()
		r_lbl.text = row_txt
		r_lbl.material = mat_direct
		if font_bold and st["is_winner"]:
			r_lbl.add_theme_font_override("font", font_bold)
		elif font_med:
			r_lbl.add_theme_font_override("font", font_med)
		r_lbl.add_theme_font_size_override("font_size", 12)
		r_lbl.add_theme_color_override("font_color", c_ink)
		row_panel.add_child(r_lbl)
		_endgame_rankings_vb.add_child(row_panel)

	# Populate Match Summary Stats
	var map_food := 0
	var map_stones := 0
	for tile in GameData.tiles.values():
		map_food += int(tile.resources.get("nourriture", 0))
		for r_name in GameConfig.RESOURCE_NAMES:
			if r_name != "nourriture":
				map_stones += int(tile.resources.get(r_name, 0))

	_endgame_stats_lbl.text = "BOARD: %dx%d  •  SURVIVORS: %d
HELD:  %d FOOD  |  %d STONES
MAP:   %d FOOD  |  %d STONES" % [
		GameData.map_size.x, GameData.map_size.y, total_alive,
		total_food, total_stones, map_food, map_stones
	]

	_endgame_layer.visible = true
	_set_endgame_spectate(false)
