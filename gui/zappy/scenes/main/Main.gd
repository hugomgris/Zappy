extends Control

@onready var _camera_rig: Node3D = %CameraRig
@onready var game_sub_viewport: SubViewport = %GameSubViewport
@onready var logo_viewport: SubViewport = %LogoViewport
@onready var post_processing: SubViewportContainer = $PostProcessing
@onready var tooltips: Control = $PostProcessing/Compositor/Tooltips
@onready var start_button: Button = $CanvasLayer/StartButton
@onready var compositor: SubViewport = $PostProcessing/Compositor

@export var map_size := Vector2i(10, 10)
@export var logo_scale := 1.0

var _hovered_tile: TileController = null
var _hovered_player: PlayerController = null
var _hovered_cell: FrameCellController = null

var _shader: ShaderMaterial = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	TooltipManager.initialize($PostProcessing/Compositor/Tooltips)
	GameData.world_initialized.connect(_on_world_initialized, CONNECT_ONE_SHOT)
	
	ColorManager.ink_shimmer_changed.connect(_on_ink_shimmer_changed)
	TimeManager.time_value_changed.connect(_on_time_value_changed)
	
	_fetch_shader_material()

	if AppState.use_mock:
		GameData.using_mock = true
		MockServer.build_mock_initial_game_state()
		MockServer.start()
		GameData.world_initialized.emit()
	else:
		ServerConnectionManager.raw_message_received.connect(ProtocolParser.handle)
		ServerConnectionManager.connection_established.connect(_on_server_connection_established, CONNECT_ONE_SHOT)
		ProtocolParser.snapshot_ready.connect(_on_snapshot_ready, CONNECT_ONE_SHOT)
		ProtocolParser.event_received.connect(_on_server_event)
		# the snapshot may already have arrived while the scene was switching
		ServerConnectionManager.flush_pending.call_deferred()

func _on_server_connection_established() -> void:
	print("[Main] Connection established - snapshot incoming")

func _on_snapshot_ready() -> void:
	print("[Main] Snapshot ready - firing world_initialized")
	GameData.world_initialized.emit()

func _on_server_event(event_type: String, data: Dictionary) -> void:
	print("RECEVIED:")
	print(data)
	
	ConsoleManager.console_update_received.emit(data) # TODO: check out where/when this should actually be emited
	var status: String = data.get("status", "")
	var msg_type: String = data.get("type", "")
	if msg_type == "resource_update":
		CommandProcessor.process_resource_update(data)
	if status == "ok" or (msg_type == "event" and status == "level_up"):
		CommandProcessor.process_command(data)
	elif msg_type == "game_end":
		CommandProcessor.process_command(data)  # TODO: game end pipeline

func _on_world_initialized() -> void:
	_camera_rig.initialize_for_map(GameData.map_size)
	if not AppState.use_mock:
		start_button.show()
		start_button.pressed.connect(_on_start_game_pressed)

func _input(event: InputEvent) -> void:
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
		if control_at_pos != null:
			return

	var pp_offset := post_processing.global_position
	var compositor_pos: Vector2 = event.position - pp_offset
	var game_offset := Vector2(135, 135)
	var local_event := event.xformed_by(Transform2D(0, -(pp_offset + game_offset)))

	game_sub_viewport.push_input(local_event)

	if event is InputEventMouseMotion:
		_do_picking_3d(local_event.position)
		_do_picking_2d(compositor_pos)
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
	
	if result:
		var collider = result.get("collider")
		if collider and collider is TileController:
			if collider != _hovered_tile:
				if _hovered_tile:
					_hovered_tile.unhovered.emit(_hovered_tile.grid_pos)
				_hovered_tile = collider
				_hovered_tile.hovered.emit(_hovered_tile.grid_pos)
		elif collider and collider is PlayerController:
			if collider != _hovered_player:
				if _hovered_player:
					_hovered_player.unhovered.emit(_hovered_player.get_player_id())
				_hovered_player = collider
				_hovered_player.hovered.emit(_hovered_player.get_player_id())
		# TODO: Fix this
		#elif collider and collider is FrameCellController:
			#print("FOUND CELL")
	else:
		if _hovered_tile:
			_hovered_tile.unhovered.emit(_hovered_tile.grid_pos)
			_hovered_tile = null
		if _hovered_player:
			_hovered_player.unhovered.emit(_hovered_player.get_player_id())
			_hovered_player = null

func _fetch_shader_material() -> void:
	_shader = post_processing.material

func _on_start_game_pressed() -> void:
	start_button.hide()
	var output = []
	var exit_code: int
	if OS.get_name() == "Windows":
		# The server runs inside WSL. ZAPPY_WSL_REPO = where the repo is in WSL (default ~/zappy).
		var repo: String = OS.get_environment("ZAPPY_WSL_REPO")
		if repo.is_empty():
			repo = "~/zappy"
		exit_code = OS.execute("wsl.exe", ["--cd", repo + "/server", "-e", "./run.sh"], output, true, true)
	else:
		# <repo>/gui/zappy/ -> <repo>/server/run.sh (no machine-specific absolute path)
		var script_path: String = ProjectSettings.globalize_path("res://").path_join("../../server/run.sh").simplify_path()
		if not FileAccess.file_exists(script_path):
			push_error("[Main] start script not found: %s" % script_path)
			start_button.show()
			return
		exit_code = OS.execute("bash", [script_path], output, true, true)
	if exit_code != 0:
		push_error("[Main] run.sh failed (exit %d): %s" % [exit_code, "\n".join(output)])
	else:
		print("[Main] Server time API started")
		
func _on_ink_shimmer_changed(value: float) -> void:
	_shader.set_shader_parameter("frame_ink_shimmer", value)
	
func _on_time_value_changed(value: int) -> void:
	if AppState.use_mock:
		MockServer.set_new_interval(value)
	else:
		ServerConnectionManager.send_time_change_request(value)
