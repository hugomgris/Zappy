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
var _game_paused: bool = false
var _time_cell: FrameCellController = null
var _follow_mode: String = "" # "" = off, "__LEADER__" = overall leader, or team name
var _last_cam_xform := Transform3D.IDENTITY

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	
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
	if _camera_rig and _camera_rig.has_signal("follow_interrupted"):
		_camera_rig.follow_interrupted.connect(func(): set_follow_mode(""))
	_on_palette_changed(ColorManager.get_palette())
	_on_misreg_scale_changed(ColorManager.get_misreg_scale())
	_style_start_button_riso_v2()

	if AppState.use_mock:
		GameData.using_mock = true
		MockServer.build_mock_initial_game_state()
		MockServer.start()
		GameData.world_initialized.emit()
	else:
		CommandProcessor.game_over.connect(_on_game_over)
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
	if start_button.visible and start_button.text == "Waiting..." and event_type in CLOCK_ACTIVE_EVENTS:
		start_button.hide()   # clock-driven events are flowing: the server is running

	ConsoleManager.console_update_received.emit(data)
	CommandProcessor.process_rfc_event(event_type, data)
	SoundManager.play_event(event_type, data)

func _on_game_over(winner: String) -> void:
	SoundManager.trigger_game_over()
	start_button.text = "Winner: %s" % winner
	start_button.tooltip_text = "Game over — winning team: %s" % winner
	start_button.disabled = true
	start_button.show()

func _on_world_initialized() -> void:
	_camera_rig.initialize_for_map(GameData.map_size)
	if _ornament_layer and _ornament_layer.has_method("build_for_map"):
		_ornament_layer.build_for_map(GameData.map_size)
	if not AppState.use_mock:
		# The GUI does NOT launch any process (security tools flag a game binary that spawns a
		# shell/wsl, and the old code only worked on one machine). The server starts paused:
		# start its clock from the server side (server/run.sh). This button is only an indicator
		# and hides itself on the first server event, which means the game is running.
		start_button.text = "Waiting..."
		start_button.tooltip_text = "The server is paused. Start it from the server terminal: server/run.sh"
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

	if event is InputEventMouseButton and not is_scroll:
		var control_at_pos := get_viewport().gui_get_hovered_control()
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _hovered_cell != null:
			if control_at_pos == null or control_at_pos == post_processing:
				if _handle_frame_cell_click(_hovered_cell):
					SoundManager.play_ui_click()
		if control_at_pos != null:
			return

	var pp_offset := post_processing.global_position
	var compositor_pos: Vector2 = event.position - pp_offset
	var game_offset := Vector2(135, 135)
	var local_event := event.xformed_by(Transform2D(0, -(pp_offset + game_offset)))

	game_sub_viewport.push_input(local_event)

	if event is InputEventMouseMotion:
		if _ornament_layer and _ornament_layer.has_method("set_cursor_pos"):
			_ornament_layer.set_cursor_pos(local_event.position)
		_do_picking_2d(compositor_pos)
		var board_rect := Rect2(Vector2.ZERO, Vector2(game_sub_viewport.size))
		if _hovered_cell != null or not _tooltips_enabled or not board_rect.has_point(local_event.position):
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
	_game_paused = paused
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
		set_game_paused(not _game_paused)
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
