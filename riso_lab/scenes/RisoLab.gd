extends Control

const V1_SHADER_PATH := "res://fixtures/v1_shaders/Risograph.gdshader"
const V2_3D_SHADER_PATH := "res://addons/riso_v2/riso_v2_3d.gdshader"
const V2_2D_SHADER_PATH := "res://addons/riso_v2/riso_v2_2d.gdshader"
const V2_PRESS_SHADER_PATH := "res://addons/riso_v2/riso_v2_press.gdshader"

const PYRAMID_PATH := "res://fixtures/models/test_player.glb"
const FRAME_ART_PATH := "res://fixtures/art/Piry_animation.png"
const FONT_PATH := "res://fixtures/fonts/JetBrainsMono-Bold.ttf"

const CAMERA_PRESETS := {
	"overview": {"size": 19.0, "target": Vector3(0.0, 0.0, -0.5)},
	"mid":      {"size": 11.5, "target": Vector3(0.0, 0.0, 0.4)},
	"close":    {"size": 6.0,  "target": Vector3(0.2, 0.5, 2.2)},
}
const CAMERA_ORDER := ["overview", "mid", "close"]
const RENDERER_ORDER := ["v2", "v1"]
const V1_VIEWS := ["final", "raw"]
const V2_VIEWS := ["final", "cov_ink0", "cov_ink1", "cov_ink2", "no_ink_mask", "raw"]
const SCALE_ORDER := [1.0, 0.5]
const SIZE_ORDER := [1080, 720, 1440]
const SHADING_MODES := ["CamRel", "World", "OFF"]
const GRAIN_PRESETS := [
	{"name": "Dry",      "grain": 0.075, "uneven": 0.16},
	{"name": "ExtraDry", "grain": 0.095, "uneven": 0.26},
	{"name": "OFF",      "grain": 0.0,   "uneven": 0.0},
]
const PALETTES := [
	{
		"id": "classic_zappy",
		"name": "Classic Zappy",
		"paper": Color(0.93, 0.91, 0.88),
		"i0": Color("#EE2272"),
		"i1": Color("#00A8B8"),
		"i2": Color("#FFE600"),
		"opacities": Vector3(0.90, 0.90, 0.90),
	},
	{
		"id": "acid_cmy",
		"name": "Acid CMY",
		"paper": Color("#F4F3EF"),
		"i0": Color("#0092D6"),
		"i1": Color("#E82384"),
		"i2": Color("#FFE800"),
		"opacities": Vector3(0.90, 0.90, 0.90),
	},
	{
		"id": "golden_pop",
		"name": "Golden Pop",
		"paper": Color("#F6F1E7"),
		"i0": Color("#EE5C00"),
		"i1": Color("#007AF0"),
		"i2": Color("#FFA8E8"),
		"opacities": Vector3(0.90, 0.92, 0.86),
	},
	{
		"id": "cyber_mint",
		"name": "Cyber Mint",
		"paper": Color("#F0F4F3"),
		"i0": Color("#5218CC"),
		"i1": Color("#F53D1E"),
		"i2": Color("#6EF2CE"),
		"opacities": Vector3(0.92, 0.92, 0.88),
	},
	{
		"id": "matcha_flame",
		"name": "Matcha Flame",
		"paper": Color("#F2EFE4"),
		"i0": Color("#007358"),
		"i1": Color("#F23018"),
		"i2": Color("#FFE800"),
		"opacities": Vector3(0.90, 0.90, 0.90),
	},
	{
		"id": "watermelon_kraft",
		"name": "Watermelon Kraft",
		"paper": Color("#E9DFC9"),
		"i0": Color("#F5256A"),
		"i1": Color("#00994D"),
		"i2": Color("#FFE600"),
		"opacities": Vector3(0.90, 0.90, 0.90),
	},
]

var _cam_idx := 0
var _yaw_deg := 45.0
var _renderer_idx := 0
var _view_idx := 0
var _scale_idx := 0
var _size_idx := 0
var _shading_idx := 0
var _show_2d := true
var _pan_enabled := false
var _pan_time := 0.0
var _boil_enabled := false
var _palette_idx := 0
var _grain_idx := 0

var _bg: ColorRect
var _post_processing: SubViewportContainer
var _compositor: SubViewport
var _game_viewport: SubViewport
var _world_env: Environment
var _camera_rig: Node3D
var _camera: Camera3D
var _overlay_2d: Control
var _hud_label: Label

var _v1_material: ShaderMaterial
var _v2_press_material: ShaderMaterial
var _v2_3d_shader: Shader
var _v2_2d_shader: Shader

var _3d_bindings: Array = []
var _2d_bindings: Array = []
var _shaded_v2_mats: Array[ShaderMaterial] = []


func _ready() -> void:
	_v2_3d_shader = load(V2_3D_SHADER_PATH)
	_v2_2d_shader = load(V2_2D_SHADER_PATH)
	_build_viewports()
	_build_camera()
	_build_specimens_3d()
	_build_specimens_2d()
	_build_hud()
	_apply_output_size()
	_apply_camera_preset()
	_apply_palette()
	_apply_shading_mode()
	_apply_renderer()
	_update_hud()


func _process(delta: float) -> void:
	if not _pan_enabled:
		return
	_pan_time += delta
	var key: String = CAMERA_ORDER[_cam_idx]
	var base_target: Vector3 = CAMERA_PRESETS[key]["target"]
	var offset_x := sin(_pan_time * 0.6) * 2.0
	_camera_rig.position = base_target + Vector3(offset_x, 0.0, -offset_x * 0.5)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_1:
			_cam_idx = 0
			_apply_camera_preset()
		KEY_2:
			_cam_idx = 1
			_apply_camera_preset()
		KEY_3:
			_cam_idx = 2
			_apply_camera_preset()
		KEY_Q:
			_yaw_deg = fposmod(_yaw_deg - 90.0, 360.0)
			_camera_rig.rotation_degrees.y = _yaw_deg
		KEY_E:
			_yaw_deg = fposmod(_yaw_deg + 90.0, 360.0)
			_camera_rig.rotation_degrees.y = _yaw_deg
		KEY_R:
			_renderer_idx = (_renderer_idx + 1) % RENDERER_ORDER.size()
			_view_idx = 0
			_apply_renderer()
		KEY_V:
			var views := _current_views()
			_view_idx = (_view_idx + 1) % views.size()
			_apply_view_mode()
		KEY_L:
			_shading_idx = (_shading_idx + 1) % SHADING_MODES.size()
			_apply_shading_mode()
		KEY_S:
			_scale_idx = (_scale_idx + 1) % SCALE_ORDER.size()
			_game_viewport.scaling_3d_scale = SCALE_ORDER[_scale_idx]
		KEY_W:
			_size_idx = (_size_idx + 1) % SIZE_ORDER.size()
			_apply_output_size()
		KEY_P:
			_pan_enabled = not _pan_enabled
			if not _pan_enabled:
				_pan_time = 0.0
				_apply_camera_preset()
		KEY_B:
			_boil_enabled = not _boil_enabled
			_v2_press_material.set_shader_parameter("boil_strength", 0.45 if _boil_enabled else 0.0)
		KEY_C:
			var step := -1 if event.shift_pressed else 1
			_palette_idx = posmod(_palette_idx + step, PALETTES.size())
			_apply_palette()
		KEY_G:
			_grain_idx = (_grain_idx + 1) % GRAIN_PRESETS.size()
			var gp: Dictionary = GRAIN_PRESETS[_grain_idx]
			_v2_press_material.set_shader_parameter("paper_grain_amount", gp["grain"])
			_v2_press_material.set_shader_parameter("ink_unevenness", gp["uneven"])
		KEY_F:
			_show_2d = not _show_2d
			_overlay_2d.visible = _show_2d
		KEY_F12:
			_capture_frame()
	_update_hud()


func _current_views() -> Array:
	return V2_VIEWS if RENDERER_ORDER[_renderer_idx] == "v2" else V1_VIEWS


# ------------------------------------------------------------------ viewports

func _build_viewports() -> void:
	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.color = Color(0.93, 0.91, 0.88, 1.0)
	add_child(_bg)

	_v1_material = ShaderMaterial.new()
	_v1_material.shader = load(V1_SHADER_PATH)
	_v1_material.set_shader_parameter("anim_speed", 0.0001)
	_v1_material.set_shader_parameter("anim_strength", 0.0)
	_v1_material.set_shader_parameter("anim_density_jitter", 0.0)
	_v1_material.set_shader_parameter("halftone_anim_strength", 0.0)
	_v1_material.set_shader_parameter("halftone_size_anim", 0.0)
	_v1_material.set_shader_parameter("halftone_opacity_anim", 0.0)
	_v1_material.set_shader_parameter("global_frame_jitter", 0.0)
	_v1_material.set_shader_parameter("frame_density_jitter", 0.0)
	_v1_material.set_shader_parameter("frame_warp_strength", 0.0)
	_v1_material.set_shader_parameter("frame_ink_shimmer", 0.0)
	_v1_material.set_shader_parameter("screen_size", Vector2(1080.0, 1080.0))

	_v2_press_material = ShaderMaterial.new()
	_v2_press_material.shader = load(V2_PRESS_SHADER_PATH)

	_post_processing = SubViewportContainer.new()
	_post_processing.name = "PostProcessing"
	_post_processing.position = Vector2.ZERO
	_post_processing.stretch = false
	add_child(_post_processing)

	_compositor = SubViewport.new()
	_compositor.name = "Compositor"
	_compositor.size = Vector2i(1080, 1080)
	_compositor.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_post_processing.add_child(_compositor)

	var game_container := SubViewportContainer.new()
	game_container.name = "GameContainer"
	game_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	game_container.stretch = true
	_compositor.add_child(game_container)

	_game_viewport = SubViewport.new()
	_game_viewport.name = "GameSubViewport"
	_game_viewport.size = Vector2i(1080, 1080)
	_game_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_game_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	game_container.add_child(_game_viewport)

	var world_env := WorldEnvironment.new()
	_world_env = Environment.new()
	var env := _world_env
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(1.0, 1.0, 1.0, 1.0)
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	world_env.environment = env
	_game_viewport.add_child(world_env)


func _build_camera() -> void:
	_camera_rig = Node3D.new()
	_camera_rig.name = "CameraRig"
	_camera_rig.rotation_degrees = Vector3(0.0, _yaw_deg, 0.0)
	_game_viewport.add_child(_camera_rig)

	var pitch := Node3D.new()
	pitch.rotation_degrees = Vector3(-60.0, 0.0, 0.0)
	_camera_rig.add_child(pitch)

	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.position = Vector3(0.0, 0.0, 25.0)
	_camera.current = true
	pitch.add_child(_camera)


# ------------------------------------------------------------------ materials

func _unshaded_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	return m


func _v2_3d_mat(
	cov0: float,
	cov1: float = 0.0,
	cov2: float = 0.0,
	shaded: bool = false,
	shadow_boost: float = 0.60,
	highlight_lift: float = 0.25,
	shadow_overprint: Vector3 = Vector3.ZERO
) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _v2_3d_shader
	m.set_shader_parameter("ink0_coverage", cov0)
	m.set_shader_parameter("ink1_coverage", cov1)
	m.set_shader_parameter("ink2_coverage", cov2)
	if shaded:
		m.set_shader_parameter("shading_strength", 1.0)
		m.set_shader_parameter("camera_relative_light", true)
		m.set_shader_parameter("shadow_density_boost", shadow_boost)
		m.set_shader_parameter("highlight_lift", highlight_lift)
		m.set_shader_parameter("shadow_overprint", shadow_overprint)
		_shaded_v2_mats.append(m)
	return m


func _v2_2d_mat(cov0: float, cov1: float = 0.0, cov2: float = 0.0, mode: int = 0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _v2_2d_shader
	m.set_shader_parameter("ink0_coverage", cov0)
	m.set_shader_parameter("ink1_coverage", cov1)
	m.set_shader_parameter("ink2_coverage", cov2)
	m.set_shader_parameter("coverage_mode", mode)
	return m


func _add_mesh(parent: Node3D, mesh: Mesh, pos: Vector3, v1_mat: Material, v2_mat: Material, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	_3d_bindings.append([mi, v1_mat, v2_mat])
	return mi


func _bind_scene_meshes(node: Node, v2_mat: Material) -> void:
	if node is MeshInstance3D:
		_3d_bindings.append([node, node.material_override, v2_mat])
	for child in node.get_children():
		_bind_scene_meshes(child, v2_mat)


# ------------------------------------------------------------------ 3D specimens

func _build_specimens_3d() -> void:
	var root := Node3D.new()
	root.name = "Specimens3D"
	_game_viewport.add_child(root)

	# 1. Coverage calibration (unshaded): Row 1 = Ink 0, Row 2 = Ink 1, Row 3 = Ink 2
	var levels := [0.0, 0.25, 0.5, 0.75, 1.0]
	for i in levels.size():
		var v: float = levels[i]
		var q := QuadMesh.new()
		q.size = Vector2(0.85, 0.85)
		_add_mesh(root, q, Vector3(-5.2 + i * 1.05, 0.0, -5.5), _unshaded_mat(Color(v, 0.0, 0.0)), _v2_3d_mat(v, 0.0, 0.0), Vector3(-90, 0, 0))
		_add_mesh(root, q, Vector3(-5.2 + i * 1.05, 0.0, -4.4), _unshaded_mat(Color(0.0, 0.0, v)), _v2_3d_mat(0.0, v, 0.0), Vector3(-90, 0, 0))
		_add_mesh(root, q, Vector3(-5.2 + i * 1.05, 0.0, -3.3), _unshaded_mat(Color(v, v, 0.0)),   _v2_3d_mat(0.0, 0.0, v), Vector3(-90, 0, 0))

	for s in 16:
		var t := float(s) / 15.0
		var strip := QuadMesh.new()
		strip.size = Vector2(0.30, 0.78)
		_add_mesh(root, strip, Vector3(0.8 + s * 0.30, 0.0, -5.5), _unshaded_mat(Color(t, 0.0, 0.0)), _v2_3d_mat(t, 0.0, 0.0), Vector3(-90, 0, 0))
		_add_mesh(root, strip, Vector3(0.8 + s * 0.30, 0.0, -4.4), _unshaded_mat(Color(0.0, 0.0, t)), _v2_3d_mat(0.0, t, 0.0), Vector3(-90, 0, 0))
		_add_mesh(root, strip, Vector3(0.8 + s * 0.30, 0.0, -3.3), _unshaded_mat(Color(t, t, 0.0)),   _v2_3d_mat(0.0, 0.0, t), Vector3(-90, 0, 0))

	# 2. Explicit 3-ink Overprints (Purple, Red-Coral, Green, Charcoal) + Opaque Depth Occlusion
	var q_op := QuadMesh.new()
	q_op.size = Vector2(1.0, 1.0)
	_add_mesh(root, q_op, Vector3(-5.2, 0.0, -1.6), _unshaded_mat(Color(0.75, 0.0, 0.80)), _v2_3d_mat(0.75, 0.80, 0.0),  Vector3(-90, 0, 0))
	_add_mesh(root, q_op, Vector3(-4.0, 0.0, -1.6), _unshaded_mat(Color(1.0, 0.4, 0.0)),   _v2_3d_mat(1.0, 0.0, 0.60),   Vector3(-90, 0, 0))
	_add_mesh(root, q_op, Vector3(-2.8, 0.0, -1.6), _unshaded_mat(Color(0.0, 0.7, 0.4)),   _v2_3d_mat(0.0, 0.85, 0.85),  Vector3(-90, 0, 0))
	_add_mesh(root, q_op, Vector3(-1.6, 0.0, -1.6), _unshaded_mat(Color(0.2, 0.2, 0.2)),   _v2_3d_mat(0.70, 0.70, 0.70), Vector3(-90, 0, 0))

	var box := BoxMesh.new()
	box.size = Vector3(1.0, 1.0, 1.0)
	_add_mesh(root, box, Vector3(-0.2, 0.5, -1.8), _unshaded_mat(Color(0.0, 0.0, 1.0)), _v2_3d_mat(0.0, 1.0, 0.0, true, 0.55, 0.34, Vector3(0.38, 0.0, 0.0)))
	_add_mesh(root, box, Vector3(0.3, 0.5, -1.2),  _unshaded_mat(Color(1.0, 0.0, 0.0)), _v2_3d_mat(1.0, 0.0, 0.0, true, 0.60, 0.32, Vector3(0.0, 0.24, 0.0)))

	# 3. Silhouette & Facet group: pyramid fixture (Zappy player shader), 3-ink thin rods, touching boxes, dot eyes
	var pyr_scene: PackedScene = load(PYRAMID_PATH)
	if pyr_scene:
		var pyr := pyr_scene.instantiate()
		pyr.position = Vector3(1.8, 0.0, -1.4)
		root.add_child(pyr)
		_bind_scene_meshes(pyr, _v2_3d_mat(0.15, 1.0, 0.0, true, 0.55, 0.34, Vector3(0.38, 0.0, 0.0)))

	var rod := CylinderMesh.new()
	rod.top_radius = 0.06
	rod.bottom_radius = 0.06
	rod.height = 1.6
	_add_mesh(root, rod, Vector3(3.0,  0.8, -1.4), _unshaded_mat(Color(0.0, 0.0, 1.0)), _v2_3d_mat(0.0, 1.0, 0.0, true))
	_add_mesh(root, rod, Vector3(3.35, 0.8, -1.4), _unshaded_mat(Color(1.0, 0.0, 0.0)), _v2_3d_mat(1.0, 0.0, 0.0, true))
	_add_mesh(root, rod, Vector3(3.70, 0.8, -1.4), _unshaded_mat(Color(1.0, 0.8, 0.0)), _v2_3d_mat(0.15, 0.0, 0.95, true))

	var sm_box := BoxMesh.new()
	sm_box.size = Vector3(0.8, 0.8, 0.8)
	_add_mesh(root, sm_box, Vector3(4.6, 0.4, -1.4), _unshaded_mat(Color(1.0, 0.0, 0.0)), _v2_3d_mat(1.0, 0.0, 0.0, true))
	_add_mesh(root, sm_box, Vector3(5.4, 0.4, -1.4), _unshaded_mat(Color(0.0, 0.0, 1.0)), _v2_3d_mat(0.0, 1.0, 0.0, true))
	_add_mesh(root, sm_box, Vector3(4.6, 0.4, -0.2), _unshaded_mat(Color(1.0, 0.0, 0.0)), _v2_3d_mat(1.0, 0.0, 0.0, true))
	_add_mesh(root, sm_box, Vector3(5.52, 0.4, -0.2), _unshaded_mat(Color(0.0, 0.0, 1.0)), _v2_3d_mat(0.0, 1.0, 0.0, true))

	var eye := SphereMesh.new()
	eye.radius = 0.1
	eye.height = 0.2
	_add_mesh(root, sm_box, Vector3(2.9, 0.4, 0.3),   _unshaded_mat(Color(1.0, 0.0, 0.0)),   _v2_3d_mat(0.75, 0.0, 0.0, true))
	_add_mesh(root, eye,    Vector3(2.7, 0.85, 0.55), _unshaded_mat(Color(0.05, 0.05, 0.05)), _v2_3d_mat(0.0, 1.0, 0.0))
	_add_mesh(root, eye,    Vector3(3.1, 0.85, 0.55), _unshaded_mat(Color(0.05, 0.05, 0.05)), _v2_3d_mat(0.0, 1.0, 0.0))

	# 4. No-ink occluder (0, 0, 0) in front of Blue box + lightly inked box
	_add_mesh(root, box,    Vector3(-4.6, 0.5, 1.8), _unshaded_mat(Color(0.0, 0.0, 1.0)),    _v2_3d_mat(0.0, 1.0, 0.0, true))
	_add_mesh(root, sm_box, Vector3(-4.1, 0.5, 2.4), _unshaded_mat(Color(1.0, 1.0, 1.0)),    _v2_3d_mat(0.0, 0.0, 0.0, true))
	_add_mesh(root, sm_box, Vector3(-2.4, 0.4, 2.0), _unshaded_mat(Color(0.95, 0.95, 0.95)), _v2_3d_mat(0.0, 0.15, 0.0, true))

	# 5. Zappy 2x2 Mini-Board (exact WorldManager light/dark tile tonal ladders) + Ink 2 cube
	var tile_mesh := BoxMesh.new()
	tile_mesh.size = Vector3(1.2, 1.0, 1.2)
	var mat_tile_light := _v2_3d_mat(0.14, 0.0, 0.0, true, 0.56, 0.0, Vector3.ZERO)
	var mat_tile_dark  := _v2_3d_mat(0.55, 0.0, 0.0, true, 1.0,  0.0, Vector3(0.0, 0.48, 0.0))
	for gx in 2:
		for gz in 2:
			var is_dark := (gx + gz) % 2 == 1
			var pos := Vector3(-0.4 + gx * 1.2, 0.5, 1.6 + gz * 1.2)
			var v1_col := Color(0.6, 0.0, 0.0) if is_dark else Color(0.25, 0.0, 0.0)
			_add_mesh(root, tile_mesh, pos, _unshaded_mat(v1_col), mat_tile_dark if is_dark else mat_tile_light)

	var mini_res := BoxMesh.new()
	mini_res.size = Vector3(0.45, 0.45, 0.45)
	_add_mesh(root, mini_res, Vector3(-0.4, 1.225, 1.6), _unshaded_mat(Color(0.0, 0.0, 1.0)), _v2_3d_mat(0.0, 1.0, 0.0, true, 0.60, 0.32, Vector3(0.24, 0.24, 0.0)))
	_add_mesh(root, mini_res, Vector3(0.8,  1.225, 2.8), _unshaded_mat(Color(1.0, 0.8, 0.0)), _v2_3d_mat(0.15, 0.0, 0.95, true, 0.60, 0.32, Vector3(0.25, 0.0, 0.0)))

	# 6. Focus group: unfocused (Blue) vs focused (Red-Coral Ink0+Ink2 overprint)
	_add_mesh(root, sm_box, Vector3(2.8, 0.4, 2.2), _unshaded_mat(Color(0.0, 0.0, 0.8)), _v2_3d_mat(0.0, 0.6, 0.0, true))
	_add_mesh(root, sm_box, Vector3(4.1, 0.4, 2.2), _unshaded_mat(Color(1.0, 0.4, 0.0)), _v2_3d_mat(1.0, 0.0, 0.55, true, 0.60, 0.32, Vector3(0.0, 0.25, 0.0)))


# ------------------------------------------------------------------ 2D specimens

func _build_specimens_2d() -> void:
	_overlay_2d = Control.new()
	_overlay_2d.name = "Specimens2D"
	_overlay_2d.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_2d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compositor.add_child(_overlay_2d)

	# 1. Warm Yellow cell backdrop (Ink 2) + Piry sprite in Darkness mode (Blue + paper-white outlines)
	var cell_bg := ColorRect.new()
	cell_bg.position = Vector2(20, 20)
	cell_bg.size = Vector2(148, 148)
	cell_bg.color = Color(1.0, 0.8, 0.0, 1.0)
	_overlay_2d.add_child(cell_bg)
	_2d_bindings.append([cell_bg, null, _v2_2d_mat(0.15, 0.0, 0.95, 0)])

	var atlas := AtlasTexture.new()
	atlas.atlas = load(FRAME_ART_PATH)
	atlas.region = Rect2(0, 0, 1080, 1080)

	var art_rect := TextureRect.new()
	art_rect.texture = atlas
	art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	art_rect.position = Vector2(24, 24)
	art_rect.size = Vector2(140, 140)
	_overlay_2d.add_child(art_rect)
	_2d_bindings.append([art_rect, null, _v2_2d_mat(0.15, 1.0, 0.0, 2)]) # Darkness mode

	# 2. Text at 3 sizes across Ink 1 (Blue), Ink 0+1 (Purple), and Ink 0+2 (Coral)
	var font: Font = load(FONT_PATH)
	var specs := [
		{"size": 14, "cov": Vector3(0.0,  1.0, 0.0)},
		{"size": 24, "cov": Vector3(0.75, 0.80, 0.0)},
		{"size": 40, "cov": Vector3(1.0,  0.0, 0.60)},
	]
	var y := 24.0
	for sp in specs:
		var sz: int = sp["size"]
		var cov: Vector3 = sp["cov"]
		var lbl := Label.new()
		lbl.text = "ZAPPY RISO %dpx" % sz
		lbl.position = Vector2(184, y)
		lbl.add_theme_font_override("font", font)
		lbl.add_theme_font_size_override("font_size", sz)
		lbl.add_theme_color_override("font_color", Color(0.05, 0.05, 0.05, 1.0))
		_overlay_2d.add_child(lbl)
		_2d_bindings.append([lbl, null, _v2_2d_mat(cov.x, cov.y, cov.z, 0)])
		y += sz + 10.0


# ------------------------------------------------------------------ HUD & state

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud_label = Label.new()
	_hud_label.add_theme_font_size_override("font_size", 13)
	_hud_label.add_theme_color_override("font_color", Color(0.1, 0.1, 0.1, 1.0))
	layer.add_child(_hud_label)


func _apply_output_size() -> void:
	var sz: int = SIZE_ORDER[_size_idx]
	_compositor.size = Vector2i(sz, sz)
	_game_viewport.size = Vector2i(sz, sz)
	_post_processing.size = Vector2(sz, sz)
	var win := get_viewport().get_visible_rect().size
	var fit := minf(win.x / float(sz), win.y / float(sz))
	_post_processing.scale = Vector2(fit, fit)
	_v1_material.set_shader_parameter("screen_size", Vector2(sz, sz))
	_hud_label.position = Vector2(12, win.y - 28)


func _apply_camera_preset() -> void:
	var key: String = CAMERA_ORDER[_cam_idx]
	var preset: Dictionary = CAMERA_PRESETS[key]
	_camera.size = preset["size"]
	_camera_rig.position = preset["target"]


func _apply_palette() -> void:
	var pal: Dictionary = PALETTES[_palette_idx]
	_bg.color = pal["paper"]
	_v2_press_material.set_shader_parameter("paper", pal["paper"])
	_v2_press_material.set_shader_parameter("ink0_color", pal["i0"])
	_v2_press_material.set_shader_parameter("ink1_color", pal["i1"])
	_v2_press_material.set_shader_parameter("ink2_color", pal["i2"])
	var op: Vector3 = pal["opacities"]
	_v2_press_material.set_shader_parameter("ink0_opacity", op.x)
	_v2_press_material.set_shader_parameter("ink1_opacity", op.y)
	_v2_press_material.set_shader_parameter("ink2_opacity", op.z)


func _apply_shading_mode() -> void:
	var mode: String = SHADING_MODES[_shading_idx]
	for m in _shaded_v2_mats:
		if mode == "OFF":
			m.set_shader_parameter("shading_strength", 0.0)
		else:
			m.set_shader_parameter("shading_strength", 1.0)
			m.set_shader_parameter("camera_relative_light", mode == "CamRel")


func _apply_renderer() -> void:
	var is_v2: bool = RENDERER_ORDER[_renderer_idx] == "v2"
	_game_viewport.transparent_bg = is_v2
	_compositor.transparent_bg = is_v2
	_world_env.background_color = Color(0.0, 0.0, 0.0, 0.0) if is_v2 else Color(1.0, 1.0, 1.0, 1.0)

	for b in _3d_bindings:
		(b[0] as MeshInstance3D).material_override = b[2] if is_v2 else b[1]
	for b in _2d_bindings:
		(b[0] as CanvasItem).material = b[2] if is_v2 else b[1]

	_apply_view_mode()


func _apply_view_mode() -> void:
	var renderer: String = RENDERER_ORDER[_renderer_idx]
	var view: String = _current_views()[_view_idx]

	if renderer == "v1":
		_post_processing.material = _v1_material if view == "final" else null
	else:
		if view == "raw":
			_post_processing.material = null
		else:
			_post_processing.material = _v2_press_material
			match view:
				"final":       _v2_press_material.set_shader_parameter("debug_view", 0)
				"cov_ink0":    _v2_press_material.set_shader_parameter("debug_view", 1)
				"cov_ink1":    _v2_press_material.set_shader_parameter("debug_view", 2)
				"cov_ink2":    _v2_press_material.set_shader_parameter("debug_view", 3)
				"no_ink_mask": _v2_press_material.set_shader_parameter("debug_view", 4)


func _update_hud() -> void:
	var sz: int = SIZE_ORDER[_size_idx]
	_hud_label.text = "[R]%s | [1/2/3]%s [Q/E]%d° | [V]%s | [L]%s | [W]%d [S]%.1f | [B]%s | [G]%s | [C]%s" % [
		RENDERER_ORDER[_renderer_idx].to_upper(),
		CAMERA_ORDER[_cam_idx],
		int(_yaw_deg),
		_current_views()[_view_idx],
		SHADING_MODES[_shading_idx],
		sz,
		SCALE_ORDER[_scale_idx],
		"Boil:ON" if _boil_enabled else "Boil:OFF",
		GRAIN_PRESETS[_grain_idx]["name"],
		PALETTES[_palette_idx]["name"],
	]


func _capture_frame() -> void:
	var dir_path := ProjectSettings.globalize_path("res://captures")
	DirAccess.make_dir_recursive_absolute(dir_path)

	var renderer: String = RENDERER_ORDER[_renderer_idx]
	var cam_name: String = CAMERA_ORDER[_cam_idx]
	var view_name: String = _current_views()[_view_idx]
	var scale_val: float = SCALE_ORDER[_scale_idx]
	var sz: int = SIZE_ORDER[_size_idx]
	var pal: Dictionary = PALETTES[_palette_idx]

	var fname := "lab_%s_%s_%s_%s_%d_%.1f.png" % [renderer, pal["id"], view_name, cam_name, sz, scale_val]
	var full_path := dir_path.path_join(fname)

	_hud_label.visible = false
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(full_path)
	_hud_label.visible = true

	var settings_path := dir_path.path_join("settings.txt")
	var f := FileAccess.open(settings_path, FileAccess.WRITE)
	if f:
		f.store_line("godot=%s" % Engine.get_version_info().get("string", "unknown"))
		f.store_line("renderer=%s" % renderer)
		f.store_line("palette=%s" % pal["id"])
		f.store_line("view=%s" % view_name)
		f.store_line("shading=%s" % SHADING_MODES[_shading_idx])
		f.store_line("camera=%s" % cam_name)
		f.store_line("yaw_deg=%d" % int(_yaw_deg))
		f.store_line("output_size=%dx%d" % [sz, sz])
		f.store_line("render_scale=%.1f" % scale_val)
		f.store_line("boil=%s" % str(_boil_enabled))
		f.store_line("grain=%s" % GRAIN_PRESETS[_grain_idx]["name"])
		f.store_line("pan=%s" % str(_pan_enabled))
		f.store_line("show_2d=%s" % str(_show_2d))
		f.close()
	print("[RisoLab] Saved capture: ", full_path)
