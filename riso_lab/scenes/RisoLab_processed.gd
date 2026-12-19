extends Control

const V1_SHADER_PATH := "res://fixtures/v1_shaders/Risograph.gdshader"
const PYRAMID_PATH := "res://fixtures/models/test_player.glb"
const FRAME_ART_PATH := "res://fixtures/art/Piry_animation.png"
const FONT_PATH := "res://fixtures/fonts/JetBrainsMono-Bold.ttf"

## Camera Settings -----------------------

const CAMERA_PRESETS := {
	"overview":	{"size": 18.0,	"target": Vector3(0.0, 0.0, 0.0)},
	"mid":		{"size": 11.0,	"target": Vector3(0.0, 0.0, 0.0)},
	"close":	{"size": 6.0,	"target": Vector3(0.0, 0.0, -2.0)},
}
const CAMERA_ORDER := ["overview", "mid", "close"]
const VIEW_ORDER := ["final", "raw"]
const SCALE_ORDER := [1.0, 0.5]

## Idx ---------------

var _cam_idx := 0
var _view_idx := 0
var _scale_idx := 0
var _show_2d := 0

## Node Settings ------------

var _post_processing: SubViewportContainer
var _compositor: SubViewport
var _game_viewport: SubViewport
var _camera_rig: Node3D
var _camera: Camera3D
var _overlay_2d: Control
var _hud_label: Label
var _v1_material: ShaderMaterial

func _ready() -> void:
	_build_viewports()
	_build_camera()
	_build_specimens_3d()
	_build_specimens_2d()
	_build_hud()
	_apply_camera_preset()
	_apply_view_mode()
	_update_hud()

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
		KEY_V:
			_view_idx = (_view_idx + 1) % VIEW_ORDER.size()
			_apply_view_mode()
		KEY_S:
			# TODO: make this into a function for tidyness?
			_scale_idx = (_scale_idx + 1) % SCALE_ORDER.size()
			_game_viewport.scaling_3d_scale = SCALE_ORDER[_scale_idx]
		KEY_F:
			_show_2d = not _show_2d
			_overlay_2d.visible = _show_2d
		KEY_F12:
			_capture_frame()

	_update_hud()

## VIEWPORTS -------------------
##
## Composition Diagram:
##
##   PostProcessing: Applies V1 shader to the whole frame
##        |
##        └ Compositor: Parent for the different viewport layers (in Zappy, 2D frame + 3D game)
##               |
##               ├ GameContainer: Viewport parent for the 3D game
##               ┆      |
##               ┆      └ GameViewport: 3D game viewport
##               ┆             |
##               ┆             └ WorldEnv (env): Environment for the 3D game viewport
##				 ┆
##               ├ FrameRoot: 2D frame parent for the 2D overlay
##				 ┆
##				 └ Tooltips: Hover-related overlay parent (renders on top of the other layers)

func _build_viewports() -> void:
	# 1 - Set the off-white background to cover the full screen
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.93, 0.91, 0.99, 1.0)
	add_child(bg)

	# 2 - Baseline V1 shader material setup (viewport/composition post-processing)
	_v1_material = ShaderMaterial.new()
	_v1_material.shader = load(V1_SHADER_PATH)
	# Deterministic still print for R1 baseline captures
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

	# 3 - PostProcessing layer setup
	_post_processing = SubViewportContainer.new()
	_post_processing.name = "PostProcessing"
	_post_processing.set_anchors_preset((Control.PRESET_FULL_RECT))
	_post_processing.stretch = true
	_post_processing.material = _v1_material
	add_child(_post_processing)

	# 4 - Compositor layer setup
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
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(1.0, 1.0, 1.0, 1.0) # V1 paper background - FULL WHITE
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	world_env.environment = env
	_game_viewport.add_child(world_env)
	
## CAMERA SETUP ------------------

func _build_camera() -> void:
	# Same rig as Zappy for ortho camera controls
	_camera_rig = Node3D.new()
	_camera_rig.name = "CameraRig"
	_camera_rig.rotation_degrees = Vector3(0.0, 45.0, 0.0)
	_game_viewport.add_child(_camera_rig)

	var pitch := Node3D.new()
	pitch.rotation_degrees = Vector3(-60.0, 0.0, 0.0)
	_camera_rig.add_child(pitch)

	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.position = Vector3(0.0, 0.0, 25.0)
	_camera.current = true
	pitch.add_child(_camera)

## 3D SPECIMENS ----------------

func _unshaded_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	return m

func _add_mesh(
	parent: Node3D,
	mesh: Mesh,
	pos: Vector3,
	mat: Material,
	rot_deg := Vector3.ZERO
	) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = pos
		mi.rotation_degrees = rot_deg
		mi.material_override = mat
		parent.add_child(mi)
		return mi

func _build_specimens_3d() -> void:
	var root := Node3D.new()
	root.name = "Specimens3D"
	_game_viewport.add_child(root)

	# 1. Coverage group: 0, .25, .5, .75, 1.0 patches + continuous ramp (Ink 1 = RED, Ink 2 = BLUE)
	var levels := [0.0, 0.25, 0.5, 0.75, 1.0]
	for i in levels.size():
		var v: float = levels[i]
		var q := QuadMesh.new()
		q.size = Vector2(0.9, 0.9)
		_add_mesh(root, q, Vector3(-5.0 + i * 1.1, 0.0, -4.5), _unshaded_mat(Color(v, 0.0, 0.0)), Vector3(-90, 0, 0))
		_add_mesh(root, q, Vector3(-5.0 + i * 1.1, 0.0, -3.3), _unshaded_mat(Color(0.0, 0.0, v)), Vector3(-90, 0, 0))

	# 2. Continuous ramps (16 thin strips)
	for s in 16:
		var t: = float (s) / 15.0
		var strip = QuadMesh.new()
		strip.size = Vector2(0.32, 0.8)
		_add_mesh(root, strip, Vector3(1.2 + s * 0.32, 0.0, -4.5), _unshaded_mat(Color(t, 0.0, 0.0)), Vector3(-90, 0, 0))
		_add_mesh(root, strip, Vector3(1.2 + s * 0.32, 0.0, -3.3), _unshaded_mat(Color(0.0, 0.0, t)), Vector3(-90, 0, 0))

	# 3. Overprint & depth occlusion
	var q_op := QuadMesh.new()
	q_op.size = Vector2(1.2, 1.2)
	_add_mesh(root, q_op, Vector3(-4.5, 0.0, -1.2), _unshaded_mat(Color(0.5, 0.0, 0.5)), Vector3(-90, 0, 0))
	_add_mesh(root, q_op, Vector3(-3.0, 0.0, -1.2), _unshaded_mat(Color(1.0, 0.0, 1.0)), Vector3(-90, 0, 0))
	var box := BoxMesh.new()
	box.size = Vector3(1.0, 1.0, 1.0)
	_add_mesh(root, box, Vector3(-1.2, 0.5, -1.4), _unshaded_mat(Color(0.0, 0.0, 1.0)))
	_add_mesh(root, box, Vector3(-0.7, 0.5, -0.8), _unshaded_mat(Color(1.0, 0.0, 0.0)))

	# 4. Silhouette group: pyramid fixture, plane, thin rods, touching shapes, narrow gap, dot eyes
	var pyr_scene: PackedScene = load(PYRAMID_PATH)
	if pyr_scene:
		var pyr := pyr_scene.instantiate()
		pyr.position = Vector3(1.5, 0.0, -1.2)
		root.add_child(pyr)

	var rod := CylinderMesh.new()
	rod.top_radius = 0.06
	rod.bottom_radius = 0.06
	rod.height = 1.6
	_add_mesh(root, rod, Vector3(3.0, 0.8, -1.2), _unshaded_mat(Color(0.0, 0.0, 1.0)))
	_add_mesh(root, rod, Vector3(3.35, 0.8, -1.2), _unshaded_mat(Color(1.0, 0.0, 0.0)))

	# 5. Touching shapes & narrow gap
	var sm_box := BoxMesh.new()
	sm_box.size = Vector3(0.8, 0.8, 0.8)
	_add_mesh(root, sm_box, Vector3(4.5, 0.4, -1.2), _unshaded_mat(Color(1.0, 0.0, 0.0)))
	_add_mesh(root, sm_box, Vector3(5.3, 0.4, -1.2), _unshaded_mat(Color(0.0, 0.0, 1.0)))
	_add_mesh(root, sm_box, Vector3(4.5, 0.4, 0.0), _unshaded_mat(Color(1.0, 0.0, 0.0)))
	_add_mesh(root, sm_box, Vector3(5.42, 0.4, 0.0), _unshaded_mat(Color(0.0, 0.0, 1.0)))

	# 6. Small dot "eyes" on a plane
	var eye := SphereMesh.new()
	eye.radius = 0.1
	eye.height = 0.2
	_add_mesh(root, sm_box, Vector3(2.8, 0.4, 0.2), _unshaded_mat(Color(1.0, 0.0, 0.0)))
	_add_mesh(root, eye, Vector3(2.6, 0.85, 0.45), _unshaded_mat(Color(0.05, 0.05, 0.05)))
	_add_mesh(root, eye, Vector3(3.0, 0.85, 0.45), _unshaded_mat(Color(0.05, 0.05, 0.05)))

	# 7. No-ink vs white-looking inked object
	_add_mesh(root, box, Vector3(-4.2, 0.5, 1.8), _unshaded_mat(Color(0.0, 0.0, 1.0)))
	_add_mesh(root, sm_box, Vector3(-3.7, 0.5, 2.4), _unshaded_mat(Color(1.0, 1.0, 1.0))) # paper/no-ink in V1
	_add_mesh(root, sm_box, Vector3(-2.0, 0.4, 2.0), _unshaded_mat(Color(0.95, 0.95, 0.95))) # white-looking

	# 8. Focus group: unfocused vs focused
	_add_mesh(root, sm_box, Vector3(0.5, 0.4, 2.2), _unshaded_mat(Color(0.0, 0.0, 0.8)))
	_add_mesh(root, sm_box, Vector3(2.0, 0.4, 2.2), _unshaded_mat(Color(1.0, 0.0, 0.0)))

## 2D SPECIMENS ----------------

func _build_specimens_2d() -> void:
	_overlay_2d = Control.new()
	_overlay_2d.name = "Specimens2D"
	_overlay_2d.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_2d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compositor.add_child(_overlay_2d)

	# 1. Frame-art crop (first 1080x1080 frame of Piry_animation.png)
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

	# 2. Text at 3 sizes
	var font: Font = load(FONT_PATH)
	var sizes := [14, 24, 40]
	var y := 24.0
	for sz in sizes:
		var lbl := Label.new()
		lbl.text = "ZAPPY RISO %dpx" % sz
		lbl.position = Vector2(180, y)
		lbl.add_theme_font_override("font", font)
		lbl.add_theme_font_size_override("font_size", sz)
		lbl.add_theme_color_override("font_color", Color(0.05, 0.05, 0.05, 1.0))
		_overlay_2d.add_child(lbl)
		y += sz + 10.0

## HUD & CAPTURE ---------------------

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud_label = Label.new()
	_hud_label.position = Vector2(16, 1044)
	_hud_label.add_theme_font_size_override("font_size", 16)
	_hud_label.add_theme_color_override("font_color", Color(0.1, 0.1, 0.1, 1.0))
	layer.add_child(_hud_label)

func _apply_camera_preset() -> void:
	var key: String = CAMERA_ORDER[_cam_idx]
	var preset: Dictionary = CAMERA_PRESETS[key]
	_camera.size = preset["size"]
	_camera_rig.position = preset["target"]

func _apply_view_mode() -> void:
	var mode: String = VIEW_ORDER[_view_idx]
	_post_processing.material = _v1_material if mode == "final" else null

func _update_hud() -> void:
	_hud_label.text = "[1/2/3] Cam: %s  |  [V] View: %s  |  [S] Scale: %.1f  |  [F] 2D: %s  |  [F12] Capture" % [
		CAMERA_ORDER[_cam_idx],
		VIEW_ORDER[_view_idx],
		SCALE_ORDER[_scale_idx],
		"ON" if _show_2d else "OFF",
	]

func _capture_frame() -> void:
	var dir_path := ProjectSettings.globalize_path("res://captures")
	DirAccess.make_dir_recursive_absolute(dir_path)

	var cam_name: String = CAMERA_ORDER[_cam_idx]
	var view_name: String = VIEW_ORDER[_view_idx]
	var scale_val: float = SCALE_ORDER[_scale_idx]
	var win_size := get_viewport().get_visible_rect().size
	var size_tag := str(int(win_size.x));

	var fname := "r0_v1_%s_%s_%s_%.1f.png" % [view_name, cam_name, size_tag, scale_val]
	var full_path := dir_path.path_join(fname)

	# Hide HUD for the capture, wait one frame, save, restore HUD
	_hud_label.visible = false
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(full_path)
	_hud_label.visible = true

	var settings_path := dir_path.path_join("settings.txt")
	var f := FileAccess.open(settings_path, FileAccess.WRITE)
	if f:
		f.store_line("godot=%s" % Engine.get_version_info().get("string", "unknown"))
		f.store_line("renderer=v1")
		f.store_line("view=%s" % view_name)
		f.store_line("camera=%s" % cam_name)
		f.store_line("output_size=%dx%d" % [int(win_size.x), int(win_size.y)])
		f.store_line("render_scale=%.1f" % scale_val)
		f.store_line("show_2d=%s" % str(_show_2d))
		f.close()
	print("[RisoLab] Saved capture: ", full_path)
