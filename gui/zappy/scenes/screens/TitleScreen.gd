extends Control

const MAIN_SCENE: String = "res://scenes/main/Main.tscn"
const RISO_PRESS_SHADER: Shader = preload("res://addons/riso_v2/riso_v2_press.gdshader")
const RISO_2D_SHADER: Shader = preload("res://addons/riso_v2/riso_v2_2d.gdshader")

const COV_KNOCKOUT     := Vector3(0.0,  0.0, 0.0)  # Bare paper white
const COV_CELL_ODD     := Vector3(0.75, 0.80, 0.0) # Purple (Pink + Blue overprint)
const COV_CELL_EVEN    := Vector3(0.15, 0.0, 0.95) # Warm Marigold Yellow
const COV_ART_RESOURCE := Vector3(1.0,  0.0, 0.60) # Red-Coral hover accent

const LOGO_CHARS: Array[String] = ["Z", "A", "P", "P", "Y"]
const LOGO_SLOT_WIDTHS: Array[float] = [180.0, 190.0, 164.0, 164.0, 170.0]
# Indexed by distance from peak: 0 = biggest ... 4 = smallest
const LOGO_STEP_SCALES: Array[float] = [1.02, 0.98, 0.94, 0.90, 0.86]
const LOGO_PULSE_FPS: float = 2.0
const ORNAMENT_ANIM_FPS: float = 12.0

const CLOUD_2D_SHADER_CODE := """
shader_type canvas_item;

uniform vec3 ink_cov = vec3(0.0, 0.44, 0.0);
uniform vec3 band_cov = vec3(0.0, 0.62, 0.0);
uniform float seed = 1.0;
uniform float aspect = 1.85;
uniform int variant = 0;
uniform int has_stars = 1;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float cloud_sdf(vec2 q, int v, float s) {
	float flip = (fract(s * 0.37) > 0.5) ? -1.0 : 1.0;
	q.x *= flip;

	float j1 = (fract(sin(s * 12.9898) * 43758.5453) - 0.5) * 0.09;
	float j2 = (fract(sin(s * 78.2330) * 43758.5453) - 0.5) * 0.09;
	float j3 = (fract(sin(s * 41.6170) * 43758.5453) - 0.5) * 0.08;

	float d = 1e5;
	if (v == 0) {
		d = min(d, length(q - vec2(-0.98, -0.06)) - 0.36);
		d = min(d, length(q - vec2(-0.54 + j1,  0.16)) - 0.50);
		d = min(d, length(q - vec2( 0.04 + j2,  0.26)) - 0.56);
		d = min(d, length(q - vec2( 0.60 + j1,  0.08)) - 0.46);
		d = min(d, length(q - vec2( 1.02, -0.10)) - 0.34);
		d = min(d, length(q - vec2(-0.70 + j3, -0.26)) - 0.38);
		d = min(d, length(q - vec2(-0.18 + j1, -0.34)) - 0.44);
		d = min(d, length(q - vec2( 0.36 + j2, -0.28)) - 0.40);
		d = min(d, length(q - vec2( 0.78, -0.22)) - 0.30);
	} else if (v == 1) {
		d = min(d, length(q - vec2(-1.26, -0.12)) - 0.30);
		d = min(d, length(q - vec2(-0.82 + j1,  0.14)) - 0.52);
		d = min(d, length(q - vec2(-0.24 + j2,  0.22)) - 0.54);
		d = min(d, length(q - vec2( 0.34 + j1,  0.04)) - 0.45);
		d = min(d, length(q - vec2( 0.86 + j3, -0.06)) - 0.37);
		d = min(d, length(q - vec2( 1.24, -0.16)) - 0.27);
		d = min(d, length(q - vec2(-0.96, -0.26)) - 0.32);
		d = min(d, length(q - vec2(-0.46 + j3, -0.34)) - 0.44);
		d = min(d, length(q - vec2( 0.12 + j2, -0.28)) - 0.40);
		d = min(d, length(q - vec2( 0.62 + j1, -0.24)) - 0.34);
		d = min(d, length(q - vec2( 1.04, -0.24)) - 0.25);
	} else if (v == 2) {
		d = min(d, length(q - vec2(-1.02, -0.08)) - 0.33);
		d = min(d, length(q - vec2(-0.56 + j1,  0.18)) - 0.50);
		d = min(d, length(q - vec2( 0.00, -0.02)) - 0.40);
		d = min(d, length(q - vec2( 0.56 + j2,  0.14)) - 0.48);
		d = min(d, length(q - vec2( 1.00, -0.10)) - 0.32);
		d = min(d, length(q - vec2(-0.68, -0.28)) - 0.36);
		d = min(d, length(q - vec2(-0.16 + j3, -0.30)) - 0.40);
		d = min(d, length(q - vec2( 0.38 + j1, -0.32)) - 0.38);
		d = min(d, length(q - vec2( 0.80, -0.22)) - 0.28);
	} else if (v == 3) {
		d = min(d, length(q - vec2(-0.56, -0.06)) - 0.32);
		d = min(d, length(q - vec2(-0.12 + j1,  0.16)) - 0.44);
		d = min(d, length(q - vec2( 0.38 + j2,  0.04)) - 0.38);
		d = min(d, length(q - vec2(-0.26 + j3, -0.22)) - 0.35);
		d = min(d, length(q - vec2( 0.24 + j1, -0.20)) - 0.33);
		d = min(d, length(q - vec2( 0.68, -0.10)) - 0.25);
	} else if (v == 4) {
		// Tall fluffy double-crown cumulus
		d = min(d, length(q - vec2(-0.74, -0.26)) - 0.34);
		d = min(d, length(q - vec2(-0.26 + j1, -0.34)) - 0.42);
		d = min(d, length(q - vec2( 0.28 + j2, -0.32)) - 0.42);
		d = min(d, length(q - vec2( 0.76, -0.24)) - 0.32);
		d = min(d, length(q - vec2(-0.42 + j3,  0.10)) - 0.44);
		d = min(d, length(q - vec2( 0.14 + j1,  0.18)) - 0.48);
		d = min(d, length(q - vec2( 0.56 + j2,  0.02)) - 0.36);
		d = min(d, length(q - vec2(-0.06 + j3,  0.46)) - 0.36);
	} else {
		// Asymmetric sweeping wind-tail puff
		d = min(d, length(q - vec2(-1.18, -0.14)) - 0.24);
		d = min(d, length(q - vec2(-0.76 + j1, -0.04)) - 0.36);
		d = min(d, length(q - vec2(-0.22 + j2,  0.12)) - 0.48);
		d = min(d, length(q - vec2( 0.36 + j1,  0.24)) - 0.52);
		d = min(d, length(q - vec2( 0.88 + j3,  0.06)) - 0.42);
		d = min(d, length(q - vec2( 1.24, -0.12)) - 0.28);
		d = min(d, length(q - vec2(-0.44, -0.26)) - 0.34);
		d = min(d, length(q - vec2( 0.16 + j3, -0.30)) - 0.40);
		d = min(d, length(q - vec2( 0.72 + j2, -0.24)) - 0.36);
	}
	return d;
}

void fragment() {
	vec2 q = vec2((UV.x * 2.0 - 1.0) * aspect, 1.0 - UV.y * 2.0);
	float d = cloud_sdf(q, variant, seed);
	if (d > 0.0) {
		discard;
	}

	float d_shifted = cloud_sdf(q - vec2(0.07, -0.17), variant, seed);
	bool in_lower_band = (d_shifted > 0.0);

	bool cutout = false;
	if (has_stars == 1) {
		float grid_scale = 2.55;
		vec2 grid_off = vec2(seed * 5.17, seed * 2.93);
		vec2 grid = q * grid_scale + grid_off;
		vec2 cell_id = floor(grid);
		vec2 f = fract(grid) - 0.5;
		vec2 jitter = (vec2(hash12(cell_id + 11.3), hash12(cell_id + 27.9)) - 0.5) * 0.22;
		vec2 star_center_q = (cell_id + 0.5 + jitter - grid_off) / grid_scale;

		if (cloud_sdf(star_center_q, variant, seed) < -0.15) {
			float rnd = hash12(cell_id + seed);
			vec2 cd = f - jitter;
			if (rnd < 0.15) {
				float r = 0.17 + 0.06 * hash12(cell_id + 4.1);
				vec2 aq = abs(cd) / r;
				if (pow(aq.x, 0.62) + pow(aq.y, 0.62) < 1.0) cutout = true;
			} else if (rnd < 0.32) {
				float r = 0.13 + 0.05 * hash12(cell_id + 8.7);
				float w = 0.030;
				if ((abs(cd.x) < w && abs(cd.y) < r) || (abs(cd.y) < w && abs(cd.x) < r)) cutout = true;
			} else if (rnd < 0.56) {
				float r = 0.048 + 0.034 * hash12(cell_id + 15.2);
				if (length(cd) < r) cutout = true;
			}
		}
	}

	vec3 out_cov = cutout ? vec3(0.0) : (in_lower_band ? band_cov : ink_cov);
	COLOR = vec4(out_cov, 1.0);
}
"""

const STAR_2D_SHADER_CODE := """
shader_type canvas_item;

uniform vec3 star_cov = vec3(0.0, 0.55, 0.0);
uniform int star_kind = 0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	bool keep = false;
	if (star_kind == 0) {
		vec2 q = abs(p);
		keep = (pow(q.x, 0.60) + pow(q.y, 0.60)) < 1.0;
	} else if (star_kind == 1) {
		keep = (abs(p.x) < 0.16 && abs(p.y) < 0.92) || (abs(p.y) < 0.16 && abs(p.x) < 0.92);
	} else if (star_kind == 2) {
		keep = length(p) < 0.72;
	} else {
		bool card = (abs(p.x) < 0.14 && abs(p.y) < 0.96) || (abs(p.y) < 0.14 && abs(p.x) < 0.96);
		vec2 r45 = vec2(p.x - p.y, p.x + p.y) * 0.70710678;
		bool diag = (abs(r45.x) < 0.12 && abs(r45.y) < 0.62) || (abs(r45.y) < 0.12 && abs(r45.x) < 0.62);
		keep = card || diag || (length(p) < 0.26);
	}
	if (!keep) {
		discard;
	}
	COLOR = vec4(star_cov, 1.0);
}
"""

var _press_mat: ShaderMaterial = null
var _riso_mats: Dictionary = {}

var _logo_nodes: Array[Control] = []
var _logo_parts: Array[Dictionary] = []
var _logo_style_mode: int = 0 # 0 = Light/Dark, 1 = Dark/Light
var _wave_step: int = 0
var _wave_dir: int = 1
var _pulse_timer: float = 0.0
var _ornament_accum: float = 0.0
var _ornament_time: float = 0.0
var _cloud_shader_2d: Shader = null
var _star_shader_2d: Shader = null
var _bob_items: Array[Dictionary] = []
var _drift_items: Array[Dictionary] = []
var _vp: SubViewport = null
var _bg_layer: Control = null
var _fg_layer: Control = null
var _cover_layer: Control = null
var _cloud_records: Array[Dictionary] = []
var _edit_mode: bool = false
var _drag_rec: Dictionary = {}
var _drag_offset: Vector2 = Vector2.ZERO
var _edit_hud: Label = null
var _next_spawn_seed: float = 301.7
var _type_sfx_player: AudioStreamPlayer = null
const KONAMI_SEQ: Array[int] = [
	KEY_UP, KEY_UP, KEY_DOWN, KEY_DOWN,
	KEY_LEFT, KEY_RIGHT, KEY_LEFT, KEY_RIGHT,
	KEY_B, KEY_A
]
var _konami_idx: int = 0
var _drone_player: AudioStreamPlayer = null
var _drone_playback: AudioStreamGeneratorPlayback = null
var _drone_mix_rate: float = 44100.0
var _bg_phases: Array[float] = [0.0, 0.0, 0.0]
var _konami_phases: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _konami_voice_targets: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _konami_voice_gains: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _konami_active: bool = false
var _konami_timer: float = 0.0
var _konami_palette_accum: float = 0.0
var _konami_burst_accum: float = 0.0
var _firework_stars: Array[Dictionary] = []
var _konami_chime_players: Array[AudioStreamPlayer] = []
var _last_chime_idx: int = -1
var _bg_drone_time: float = 0.0
var _menu_center: CenterContainer = null
var _footer_center: CenterContainer = null
var _panel_layer: Control = null
var _panel_scrim: ColorRect = null
var _options_card: PanelContainer = null
var _about_card: PanelContainer = null
var _palette_val_lbl: Label = null
var _mute_val_btn: Button = null
var _display_val_btn: Button = null
var _active_panel: String = ""

var ip_field: LineEdit = null
var port_field: LineEdit = null
var connect_btn: Button = null
var mock_btn: Button = null
var options_btn: Button = null
var about_btn: Button = null
var status_label: Label = null
var _status_text: String = ""
var _hover_hint: String = ""

func _ready() -> void:
	var _boot_root := get_tree().root
	_boot_root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	_boot_root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	_boot_root.content_scale_size = Vector2i(1080, 1080)
	_build_scene()

	ColorManager.palette_changed.connect(_on_palette_changed)
	ColorManager.ink_shimmer_changed.connect(_on_ink_shimmer_changed)
	ColorManager.misreg_scale_changed.connect(_on_misreg_scale_changed)
	_on_palette_changed(ColorManager.get_palette())
	_on_misreg_scale_changed(ColorManager.get_misreg_scale())

	SoundManager.set_leading_level(1)
	SoundManager.start_soundscape()

func _get_riso_mat(cov: Vector3, mode: int) -> ShaderMaterial:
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

func _build_scene() -> void:
	var font_display: Font = load("res://assets/fonts/ZappyDisplay-Black.ttf")
	var font_bold: Font = load("res://assets/fonts/JetBrainsMono-ExtraBold.ttf")
	var font_med: Font = load("res://assets/fonts/JetBrainsMono-Medium.ttf")

	var mat_ink := _get_riso_mat(COV_CELL_ODD, 0)
	var mat_yellow := _get_riso_mat(COV_CELL_EVEN, 0)
	var mat_direct := _get_riso_mat(Vector3(1.0, 1.0, 1.0), 3)

	# 1. Riso V2 Press Post-Processing wrapper
	var pp := SubViewportContainer.new()
	pp.name = "PostProcessing"
	pp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pp.stretch = true
	_press_mat = ShaderMaterial.new()
	_press_mat.shader = RISO_PRESS_SHADER
	_press_mat.set_shader_parameter("ink0_pitch_px", 2.6)
	_press_mat.set_shader_parameter("ink1_pitch_px", 2.6)
	_press_mat.set_shader_parameter("ink2_pitch_px", 2.6)
	_press_mat.set_shader_parameter("ui_frame_pitch_px", 2.25)
	_press_mat.set_shader_parameter("ui_hover_pitch_px", 3.2)
	_press_mat.set_shader_parameter("ui_hover_rect_px", Vector4.ZERO)
	pp.material = _press_mat
	add_child(pp)

	var vp := SubViewport.new()
	_vp = vp
	vp.name = "TitleViewport"
	vp.handle_input_locally = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	pp.add_child(vp)

	# 2. Bare paper background (0 ink coverage)
	var paper_bg := ColorRect.new()
	paper_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	paper_bg.color = Color(0.0, 0.0, 0.0, 1.0)
	paper_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vp.add_child(paper_bg)

	# Layer slot for Pass 2 (clouds/stars) & Pass 4 (mascots)
	var bg_ornaments := Control.new()
	_bg_layer = bg_ornaments
	bg_ornaments.name = "BgOrnaments"
	bg_ornaments.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg_ornaments.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vp.add_child(bg_ornaments)

	# 3. Upper-middle Hero Region: Protagonist ZAPPY! Logo
	var logo_stage := CenterContainer.new()
	logo_stage.name = "LogoStage"
	logo_stage.anchor_left = 0.0
	logo_stage.anchor_top = 0.0
	logo_stage.anchor_right = 1.0
	logo_stage.anchor_bottom = 0.56
	logo_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vp.add_child(logo_stage)

	var logo_vbox := VBoxContainer.new()
	logo_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	logo_vbox.add_theme_constant_override("separation", 10)
	logo_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo_stage.add_child(logo_vbox)

	var logo_row := HBoxContainer.new()
	logo_row.alignment = BoxContainer.ALIGNMENT_CENTER
	logo_row.add_theme_constant_override("separation", 26)
	logo_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo_vbox.add_child(logo_row)

	var subtitle_lbl := Label.new()
	subtitle_lbl.name = "SubtitleLabel"
	subtitle_lbl.text = "Trantorian's Guide to Ascension: Eat, Incantate, Repeat!"
	subtitle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	subtitle_lbl.material = mat_ink
	if font_bold:
		subtitle_lbl.add_theme_font_override("font", font_bold)
	subtitle_lbl.add_theme_font_size_override("font_size", 15)
	logo_vbox.add_child(subtitle_lbl)

	for i in range(LOGO_CHARS.size()):
		var ch := LOGO_CHARS[i]
		var slot := Control.new()
		slot.custom_minimum_size = Vector2(LOGO_SLOT_WIDTHS[i], 232.0)
		slot.pivot_offset = slot.custom_minimum_size * 0.5
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE

		# Offset 2-pass shadow
		var shadow := Label.new()
		shadow.text = ch
		shadow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		shadow.position = Vector2(10.0, 10.0)
		shadow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		shadow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if font_display:
			shadow.add_theme_font_override("font", font_display)
		shadow.add_theme_font_size_override("font_size", 210)
		slot.add_child(shadow)

		var fg := Label.new()
		fg.text = ch
		fg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		fg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		fg.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		fg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if font_display:
			fg.add_theme_font_override("font", font_display)
		fg.add_theme_font_size_override("font_size", 210)
		slot.add_child(fg)

		logo_row.add_child(slot)
		_logo_nodes.append(slot)
		_logo_parts.append({"shadow": shadow, "fg": fg})
	_apply_logo_style()
	_apply_logo_wave()

	# Foreground ornament layer (tucks gently over lower edges of ZAPPY!, behind MenuDock)
	var fg_ornaments := Control.new()
	_fg_layer = fg_ornaments
	fg_ornaments.name = "FgOrnaments"
	fg_ornaments.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fg_ornaments.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vp.add_child(fg_ornaments)

	# 4. Main Play Dock (IP / Port + Mock / Big Connect + Hover Description)
	var menu_center := CenterContainer.new()
	_menu_center = menu_center
	menu_center.name = "MenuDock"
	menu_center.anchor_left = 0.0
	menu_center.anchor_right = 1.0
	menu_center.anchor_top = 1.0
	menu_center.anchor_bottom = 1.0
	menu_center.offset_top = -456.0
	menu_center.offset_bottom = -216.0
	vp.add_child(menu_center)

	var menu_vbox := VBoxContainer.new()
	menu_vbox.custom_minimum_size = Vector2(340.0, 0.0)
	menu_vbox.add_theme_constant_override("separation", 10)
	menu_center.add_child(menu_vbox)

	# Row 1: [ SERVER IP | 127.0.0.1 ]
	var ip_pack := _make_split_field("SERVER IP", AppState.server_ip, "127.0.0.1", 104.0, 236.0, font_bold, font_med, mat_direct)
	ip_field = ip_pack["input"]
	ip_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip_field.text_submitted.connect(func(_t: String): _on_connect())
	ip_field.text_changed.connect(func(_t: String): _play_type_sfx())
	_wire_hover_hint(ip_pack["box"], "SERVER IP ADDRESS FOR AN ONLINE GAME")
	_wire_hover_hint(ip_field, "SERVER IP ADDRESS FOR AN ONLINE GAME")
	menu_vbox.add_child(ip_pack["box"])

	# Row 2: [ PORT | 8674 ]  [ MOCK SERVER ]
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	menu_vbox.add_child(row2)

	var port_pack := _make_split_field("PORT", str(AppState.server_port), "4242", 64.0, 102.0, font_bold, font_med, mat_direct)
	port_field = port_pack["input"]
	port_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	port_field.text_submitted.connect(func(_t: String): _on_connect())
	port_field.text_changed.connect(func(_t: String): _play_type_sfx())
	_wire_hover_hint(port_pack["box"], "SERVER TCP PORT NUMBER")
	_wire_hover_hint(port_field, "SERVER TCP PORT NUMBER")
	row2.add_child(port_pack["box"])

	mock_btn = _make_riso_btn("MOCK SERVER", font_bold, mat_direct, false)
	mock_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mock_btn.custom_minimum_size = Vector2(0.0, 40.0)
	mock_btn.pressed.connect(_on_mock)
	_wire_hover_hint(mock_btn, "LAUNCH AN OFFLINE GAME FOR TESTING")
	row2.add_child(mock_btn)

	# Row 3: Big full-width primary [ CONNECT ] button
	connect_btn = _make_riso_btn("CONNECT", font_bold, mat_direct, true)
	connect_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	connect_btn.custom_minimum_size = Vector2(0.0, 48.0)
	connect_btn.add_theme_font_size_override("font_size", 18)
	connect_btn.pressed.connect(_on_connect)
	_wire_hover_hint(connect_btn, "CONNECT TO A LIVE SERVER AND START AN ONLINE GAME")
	menu_vbox.add_child(connect_btn)

	# Hover description / status line directly below CONNECT
	status_label = Label.new()
	status_label.text = ""
	status_label.custom_minimum_size = Vector2(340.0, 36.0)
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_label.material = mat_ink
	if font_bold:
		status_label.add_theme_font_override("font", font_bold)
	status_label.add_theme_font_size_override("font_size", 13)
	menu_vbox.add_child(status_label)

	# 4b. Secondary Footer Dock (OPTIONS | ABOUT) separated toward bottom of screen
	var footer_center := CenterContainer.new()
	_footer_center = footer_center
	footer_center.name = "FooterDock"
	footer_center.anchor_left = 0.0
	footer_center.anchor_right = 1.0
	footer_center.anchor_top = 1.0
	footer_center.anchor_bottom = 1.0
	footer_center.offset_top = -104.0
	footer_center.offset_bottom = -56.0
	vp.add_child(footer_center)

	var footer_row := HBoxContainer.new()
	footer_row.custom_minimum_size = Vector2(340.0, 0.0)
	footer_row.add_theme_constant_override("separation", 10)
	footer_center.add_child(footer_row)

	options_btn = _make_riso_btn("OPTIONS", font_bold, mat_direct, false)
	options_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	options_btn.custom_minimum_size = Vector2(0.0, 38.0)
	options_btn.pressed.connect(_on_options)
	footer_row.add_child(options_btn)

	about_btn = _make_riso_btn("ABOUT", font_bold, mat_direct, false)
	about_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	about_btn.custom_minimum_size = Vector2(0.0, 38.0)
	about_btn.pressed.connect(_on_about)
	footer_row.add_child(about_btn)

	# 5. Button-covering foreground cloud layer (MOUSE_FILTER_IGNORE; ready for cursor-parting!)
	var cover_ornaments := Control.new()
	_cover_layer = cover_ornaments
	cover_ornaments.name = "CoverOrnaments"
	cover_ornaments.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover_ornaments.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vp.add_child(cover_ornaments)

	_build_clouds_and_stars(bg_ornaments, fg_ornaments, cover_ornaments)

	# 6. Options & About Panel Layer (inside Riso viewport, above clouds & buttons)
	_panel_layer = Control.new()
	_panel_layer.name = "PanelLayer"
	_panel_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vp.add_child(_panel_layer)
	_build_options_and_about_panels(font_bold, font_med, mat_direct)

	# Top-right Quit [ X ] button on the main title screen
	var quit_btn := _make_riso_btn("X", font_bold, mat_direct, true)
	quit_btn.name = "QuitButton"
	quit_btn.custom_minimum_size = Vector2(44.0, 40.0)
	quit_btn.position = Vector2(1080.0 - 44.0 - 24.0, 24.0)
	quit_btn.pressed.connect(func(): get_tree().quit())
	vp.add_child(quit_btn)

	# Dev Cloud Composer HUD (hidden unless Edit Mode [E] is active)
	_edit_hud = Label.new()
	_edit_hud.visible = false
	_edit_hud.position = Vector2(14.0, 12.0)
	_edit_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hud_sb := StyleBoxFlat.new()
	hud_sb.bg_color = Color(0.08, 0.08, 0.12, 0.86)
	hud_sb.set_content_margin_all(8)
	_edit_hud.add_theme_stylebox_override("normal", hud_sb)
	_edit_hud.add_theme_color_override("font_color", Color(0.98, 0.96, 0.90, 1.0))
	if font_bold:
		_edit_hud.add_theme_font_override("font", font_bold)
	_edit_hud.add_theme_font_size_override("font_size", 13)
	add_child(_edit_hud)
	_init_type_sfx()
	_init_drone_synth()
	_init_konami_chimes()

func _make_split_field(
	tag_text: String,
	initial: String,
	placeholder: String,
	tag_w: float,
	input_w: float,
	font_bold: Font,
	font_med: Font,
	mat_direct: Material
) -> Dictionary:
	var c_ink := Color(COV_CELL_ODD.x, COV_CELL_ODD.y, COV_CELL_ODD.z, 1.0)
	var c_accent := Color(COV_CELL_EVEN.x, COV_CELL_EVEN.y, COV_CELL_EVEN.z, 1.0)
	var c_paper := Color(0.0, 0.0, 0.0, 1.0)
	var c_focus := Color(COV_ART_RESOURCE.x, COV_ART_RESOURCE.y, COV_ART_RESOURCE.z, 1.0)

	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.custom_minimum_size = Vector2(tag_w + input_w, 40.0)

	# Left solid ink cap
	var tag_panel := PanelContainer.new()
	tag_panel.custom_minimum_size = Vector2(tag_w, 40.0)
	tag_panel.material = mat_direct
	var tag_sb := StyleBoxFlat.new()
	tag_sb.bg_color = c_ink
	tag_sb.border_color = c_ink
	tag_sb.set_border_width_all(2)
	tag_sb.set_content_margin_all(4)
	tag_sb.shadow_color = c_ink
	tag_sb.shadow_size = 1
	tag_sb.shadow_offset = Vector2(4.0, 4.0)
	tag_panel.add_theme_stylebox_override("panel", tag_sb)

	var tag_lbl := Label.new()
	tag_lbl.text = tag_text
	tag_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tag_lbl.material = mat_direct
	if font_bold:
		tag_lbl.add_theme_font_override("font", font_bold)
	tag_lbl.add_theme_font_size_override("font_size", 13)
	tag_lbl.add_theme_color_override("font_color", c_accent)
	tag_panel.add_child(tag_lbl)
	box.add_child(tag_panel)

	# Right bordered paper input fused flush against the cap
	var le := LineEdit.new()
	le.text = initial
	le.placeholder_text = placeholder
	le.alignment = HORIZONTAL_ALIGNMENT_CENTER
	le.custom_minimum_size = Vector2(input_w, 40.0)
	le.material = mat_direct
	if font_med:
		le.add_theme_font_override("font", font_med)
	le.add_theme_font_size_override("font_size", 15)

	var sb_norm := StyleBoxFlat.new()
	sb_norm.bg_color = c_paper
	sb_norm.border_color = c_ink
	sb_norm.border_width_left = 0
	sb_norm.border_width_top = 2
	sb_norm.border_width_right = 2
	sb_norm.border_width_bottom = 2
	sb_norm.set_content_margin_all(4)
	sb_norm.shadow_color = c_ink
	sb_norm.shadow_size = 1
	sb_norm.shadow_offset = Vector2(4.0, 4.0)

	var sb_focus := sb_norm.duplicate()
	sb_focus.border_color = c_focus

	le.add_theme_stylebox_override("normal", sb_norm)
	le.add_theme_stylebox_override("focus", sb_focus)
	le.add_theme_color_override("font_color", c_ink)
	le.add_theme_color_override("font_placeholder_color", Color(c_ink.r, c_ink.g, c_ink.b, 0.45))
	le.add_theme_color_override("caret_color", c_focus)
	le.mouse_entered.connect(func(): SoundManager.play_ui_hover())
	box.add_child(le)

	return {"box": box, "input": le}

func _make_riso_btn(txt: String, font_bold: Font, mat_direct: Material, primary: bool) -> Button:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_NONE
	b.material = mat_direct
	if font_bold:
		b.add_theme_font_override("font", font_bold)
	b.add_theme_font_size_override("font_size", 14)

	var c_ink := Color(COV_CELL_ODD.x, COV_CELL_ODD.y, COV_CELL_ODD.z, 1.0)
	var c_accent := Color(COV_CELL_EVEN.x, COV_CELL_EVEN.y, COV_CELL_EVEN.z, 1.0)
	var c_hover := Color(COV_ART_RESOURCE.x, COV_ART_RESOURCE.y, COV_ART_RESOURCE.z, 1.0)
	var c_paper := Color(0.0, 0.0, 0.0, 1.0)

	var sb_norm := StyleBoxFlat.new()
	sb_norm.bg_color = c_accent if primary else c_paper
	sb_norm.border_color = c_ink
	sb_norm.set_border_width_all(2)
	sb_norm.set_content_margin_all(4)
	sb_norm.shadow_color = c_ink
	sb_norm.shadow_size = 1
	sb_norm.shadow_offset = Vector2(4.0, 4.0)

	var sb_hover := StyleBoxFlat.new()
	sb_hover.bg_color = c_hover
	sb_hover.border_color = c_ink
	sb_hover.set_border_width_all(2)
	sb_hover.set_content_margin_all(4)
	sb_hover.shadow_color = c_ink
	sb_hover.shadow_size = 1
	sb_hover.shadow_offset = Vector2(4.0, 4.0)

	var sb_pressed := StyleBoxFlat.new()
	sb_pressed.bg_color = c_ink
	sb_pressed.border_color = c_ink
	sb_pressed.set_border_width_all(2)
	sb_pressed.set_content_margin_all(4)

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

func _apply_logo_wave() -> void:
	for i in range(_logo_nodes.size()):
		var dist := mini(absi(i - _wave_step), LOGO_STEP_SCALES.size() - 1)
		var s: float = LOGO_STEP_SCALES[dist]
		_logo_nodes[i].scale = Vector2(s, s)

func _process(delta: float) -> void:
	_step_drone_synth(delta)
	_pulse_timer += delta
	if _pulse_timer >= 1.0 / LOGO_PULSE_FPS:
		_pulse_timer -= 1.0 / LOGO_PULSE_FPS
		_wave_step += _wave_dir
		if _wave_step >= _logo_nodes.size() - 1:
			_wave_step = _logo_nodes.size() - 1
			_wave_dir = -1
		elif _wave_step <= 0:
			_wave_step = 0
			_wave_dir = 1
		_apply_logo_wave()

	if not _edit_mode:
		_ornament_accum += delta
		var step := 1.0 / ORNAMENT_ANIM_FPS
		if _ornament_accum >= step:
			_ornament_accum = fmod(_ornament_accum, step)
			_ornament_time += step
			_step_ornaments(step)
			if _konami_active:
				_step_konami_celebration(step)

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == KEY_F12:
		_capture_frame()
	elif event.keycode == KEY_C:
		if event.shift_pressed:
			ColorManager.prev_palette()
		else:
			ColorManager.next_palette()
	elif event.keycode == KEY_M:
		SoundManager.toggle_mute()
		_sync_bg_drones_mute()
	elif event.keycode == KEY_L:
		_logo_style_mode = (_logo_style_mode + 1) % 2
		_apply_logo_style()
	elif event.keycode == KEY_E:
		_toggle_edit_mode()
	elif event.keycode == KEY_F9:
		_export_cloud_layout()
	elif event.keycode == KEY_ESCAPE and not _active_panel.is_empty():
		_close_panels()
		get_viewport().set_input_as_handled()
	if not _edit_mode:
		_check_konami(event.keycode)


func _capture_frame() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir_path := ProjectSettings.globalize_path("res://captures")
	DirAccess.make_dir_recursive_absolute(dir_path)
	var sz := get_viewport().get_visible_rect().size
	var ts := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var pal_id: String = str(ColorManager.get_palette().get("id", "default"))
	var fname := "zappy_title_%s_%dx%d_%s.png" % [pal_id, int(sz.x), int(sz.y), ts]
	var full_path := dir_path.path_join(fname)
	var err := img.save_png(full_path)
	if err == OK:
		print("[Capture] Saved: ", full_path)
	else:
		push_error("[Capture] Failed to save: " + full_path)

func _on_palette_changed(palette: Dictionary) -> void:
	if _press_mat == null:
		return
	_press_mat.set_shader_parameter("paper", palette["paper"])
	_press_mat.set_shader_parameter("ink0_color", palette["ink0"])
	_press_mat.set_shader_parameter("ink1_color", palette["ink1"])
	_press_mat.set_shader_parameter("ink2_color", palette["ink2"])
	var op: Vector3 = palette.get("opacities", Vector3(0.88, 0.87, 0.90))
	_press_mat.set_shader_parameter("ink0_opacity", op.x)
	_press_mat.set_shader_parameter("ink1_opacity", op.y)
	_press_mat.set_shader_parameter("ink2_opacity", op.z)

func _on_ink_shimmer_changed(value: float) -> void:
	if _press_mat:
		_press_mat.set_shader_parameter("boil_strength", clampf(value, 0.0, 1.0))

func _on_misreg_scale_changed(value: float) -> void:
	if _press_mat:
		_press_mat.set_shader_parameter("misreg_scale", value)

func _clear_conn_callbacks() -> void:
	if ServerConnectionManager.connection_established.is_connected(_on_success):
		ServerConnectionManager.connection_established.disconnect(_on_success)
	if ServerConnectionManager.connection_failed.is_connected(_on_fail):
		ServerConnectionManager.connection_failed.disconnect(_on_fail)

func _on_connect() -> void:
	_clear_conn_callbacks()
	_set_status_text("CONNECTING...")
	connect_btn.disabled = true
	AppState.use_mock = false
	AppState.server_ip = ip_field.text.strip_edges()
	AppState.server_port = int(port_field.text.strip_edges())
	ServerConnectionManager.connection_established.connect(_on_success, CONNECT_ONE_SHOT)
	ServerConnectionManager.connection_failed.connect(_on_fail, CONNECT_ONE_SHOT)
	ServerConnectionManager.connect_to_server(AppState.server_ip, AppState.server_port)

func _on_success() -> void:
	_clear_conn_callbacks()
	get_tree().change_scene_to_file(MAIN_SCENE)

func _on_fail() -> void:
	_clear_conn_callbacks()
	_set_status_text("CONNECTION FAILED — CHECK IP / PORT")
	connect_btn.disabled = false

func _on_mock() -> void:
	_clear_conn_callbacks()
	AppState.use_mock = true
	get_tree().change_scene_to_file(MAIN_SCENE)

func _on_options() -> void:
	_toggle_panel("options")

func _on_about() -> void:
	_toggle_panel("about")

func _cloud_tone_2d(tone_id: int) -> Array[Vector3]:
	match tone_id:
		0: return [Vector3(0.0, 0.44, 0.0), Vector3(0.0, 0.60, 0.0)]      # Classic mid ink1
		1: return [Vector3(0.0, 0.24, 0.0), Vector3(0.0, 0.36, 0.0)]      # Pale airy cyan mist
		2: return [Vector3(0.0, 0.60, 0.0), Vector3(0.0, 0.76, 0.0)]      # Deep rich ink1
		3: return [Vector3(0.32, 0.38, 0.0), Vector3(0.46, 0.52, 0.0)]    # Dusk plum/indigo overprint
		4: return [Vector3(0.18, 0.22, 0.0), Vector3(0.28, 0.34, 0.0)]    # Soft pale plum mist
		_: return [Vector3(0.22, 0.22, 0.12), Vector3(0.34, 0.34, 0.18)]  # Warm twilight overprint

func _spawn_cloud_2d(
	parent: Control,
	center_pos: Vector2,
	width_px: float,
	variant: int,
	seed_val: float,
	tone_id: int,
	has_stars: int,
	bob_amp: float = 5.0,
	bob_speed: float = 0.45,
	phase: float = 0.0
) -> ColorRect:
	var aspect: float = 1.48 if variant == 4 else (2.10 if variant == 5 else (2.05 if variant == 1 else (1.55 if variant == 3 else 1.82)))
	var sz := Vector2(width_px, width_px / aspect)
	var tone := _cloud_tone_2d(tone_id)

	var mat := ShaderMaterial.new()
	mat.shader = _cloud_shader_2d
	mat.set_shader_parameter("ink_cov", tone[0])
	mat.set_shader_parameter("band_cov", tone[1])
	mat.set_shader_parameter("seed", seed_val)
	mat.set_shader_parameter("aspect", aspect)
	mat.set_shader_parameter("variant", variant)
	mat.set_shader_parameter("has_stars", has_stars)

	var rect := ColorRect.new()
	rect.size = sz
	rect.position = center_pos - sz * 0.5
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = mat
	parent.add_child(rect)

	var bob_entry: Dictionary = {}
	if bob_amp > 0.0:
		bob_entry = {
			"node": rect,
			"base_pos": rect.position,
			"amp_y": bob_amp,
			"amp_x": bob_amp * 0.35,
			"speed": bob_speed,
			"phase": phase,
			"is_cloud": true,
			"push": Vector2.ZERO,
			"push_radius": maxf(190.0, width_px * 0.55),
		}
		_bob_items.append(bob_entry)

	var layer_name := "bg"
	if parent == _fg_layer:
		layer_name = "fg"
	elif parent == _cover_layer:
		layer_name = "cover"

	_cloud_records.append({
		"node": rect,
		"mat": mat,
		"layer": layer_name,
		"center": center_pos,
		"width": width_px,
		"variant": variant,
		"seed": seed_val,
		"tone": tone_id,
		"has_stars": has_stars,
		"bob_amp": bob_amp,
		"bob_speed": bob_speed,
		"phase": phase,
		"bob_entry": bob_entry,
	})
	return rect

func _spawn_star_2d(
	parent: Control,
	center_pos: Vector2,
	size_px: float,
	kind: int,
	cov: Vector3,
	phase: float
) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = _star_shader_2d
	mat.set_shader_parameter("star_cov", cov)
	mat.set_shader_parameter("star_kind", kind)

	var rect := ColorRect.new()
	rect.size = Vector2(size_px, size_px)
	rect.position = center_pos - rect.size * 0.5
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = mat
	parent.add_child(rect)

	_bob_items.append({
		"node": rect,
		"base_pos": rect.position,
		"amp_y": 3.0,
		"amp_x": 0.0,
		"speed": 0.65,
		"phase": phase,
	})

func _build_clouds_and_stars(bg_layer: Control, fg_layer: Control, cover_layer: Control) -> void:
	if _cloud_shader_2d == null:
		_cloud_shader_2d = Shader.new()
		_cloud_shader_2d.code = CLOUD_2D_SHADER_CODE
	if _star_shader_2d == null:
		_star_shader_2d = Shader.new()
		_star_shader_2d.code = STAR_2D_SHADER_CODE

	# 1. Authored Cloud Composition (baked from captures/cloud_layout.json)
	var default_clouds: Array[Dictionary] = [
		{"layer": "bg", "x": 538.0,  "y": 899.0,  "w": 196.0, "variant": 1, "seed": 316.3, "tone": 5, "has_stars": 1},
		{"layer": "bg", "x": 1083.0, "y": 563.0,  "w": 416.0, "variant": 0, "seed": 476.9, "tone": 4, "has_stars": 1},
		{"layer": "bg", "x": 454.0,  "y": 898.0,  "w": 200.0, "variant": 0, "seed": 411.2, "tone": 1, "has_stars": 1},
		{"layer": "bg", "x": 144.0,  "y": 878.0,  "w": 536.0, "variant": 1, "seed": 316.3, "tone": 3, "has_stars": 1},
		{"layer": "bg", "x": 625.0,  "y": 1001.0, "w": 412.0, "variant": 1, "seed": 418.5, "tone": 3, "has_stars": 1},
		{"layer": "bg", "x": 1055.0, "y": 717.0,  "w": 536.0, "variant": 0, "seed": 360.1, "tone": 1, "has_stars": 1},
		{"layer": "bg", "x": 114.0,  "y": 1005.0, "w": 560.0, "variant": 4, "seed": 309.0, "tone": 2, "has_stars": 1},
		{"layer": "bg", "x": 1001.0, "y": 905.0,  "w": 752.0, "variant": 0, "seed": 338.2, "tone": 5, "has_stars": 1},
		{"layer": "bg", "x": 814.0,  "y": 1047.0, "w": 776.0, "variant": 1, "seed": 323.6, "tone": 0, "has_stars": 1},
		{"layer": "bg", "x": 1022.0, "y": 950.0,  "w": 392.0, "variant": 0, "seed": 330.9, "tone": 4, "has_stars": 1},
		{"layer": "bg", "x": 293.0,  "y": 998.0,  "w": 368.0, "variant": 0, "seed": 345.5, "tone": 4, "has_stars": 1},
		{"layer": "bg", "x": 227.0,  "y": 1055.0, "w": 464.0, "variant": 5, "seed": 352.8, "tone": 5, "has_stars": 1},
		{"layer": "bg", "x": 810.0,  "y": 578.0,  "w": 220.0, "variant": 0, "seed": 403.9, "tone": 0, "has_stars": 1},
		{"layer": "bg", "x": 207.0,  "y": 562.0,  "w": 224.0, "variant": 0, "seed": 389.3, "tone": 1, "has_stars": 1},
		{"layer": "bg", "x": 710.0,  "y": 612.0,  "w": 320.0, "variant": 0, "seed": 367.4, "tone": 3, "has_stars": 1},
		{"layer": "bg", "x": 254.0,  "y": 696.0,  "w": 560.0, "variant": 3, "seed": 374.7, "tone": 0, "has_stars": 1},
		{"layer": "bg", "x": 508.0,  "y": 923.0,  "w": 148.0, "variant": 0, "seed": 425.8, "tone": 3, "has_stars": 1},
		{"layer": "bg", "x": 38.0,   "y": 609.0,  "w": 536.0, "variant": 0, "seed": 382.0, "tone": 3, "has_stars": 1},
		{"layer": "bg", "x": 770.0,  "y": 664.0,  "w": 224.0, "variant": 0, "seed": 396.6, "tone": 1, "has_stars": 1},
		{"layer": "bg", "x": 1127.0, "y": 451.0,  "w": 320.0, "variant": 4, "seed": 484.2, "tone": 2, "has_stars": 1},
	]
	for idx in range(default_clouds.size()):
		var c: Dictionary = default_clouds[idx]
		var target_layer: Control = bg_layer
		if c["layer"] == "fg":
			target_layer = fg_layer
		elif c["layer"] == "cover":
			target_layer = cover_layer
		var amp: float = 3.2 if float(c["y"]) < 820.0 else 2.4
		var spd: float = 0.28 + float(idx % 5) * 0.03
		_spawn_cloud_2d(
			target_layer, Vector2(float(c["x"]), float(c["y"])), float(c["w"]),
			int(c["variant"]), float(c["seed"]), int(c["tone"]), int(c["has_stars"]),
			amp, spd, float(idx) * 0.72
		)

	# 2. Starfield Scattered Across the Open Upper Sky & Mid-Sky Pocket
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var star_points: Array[Vector2] = [
		# Top sky band above ZAPPY (y = 50..150)
		Vector2(95,  88),  Vector2(235, 62),  Vector2(385, 108), Vector2(540, 68),
		Vector2(695, 102), Vector2(845, 58),  Vector2(975, 96),
		Vector2(165, 148), Vector2(455, 142), Vector2(625, 146), Vector2(910, 152),
		# Flanking edges beside ZAPPY
		Vector2(42,  265), Vector2(1038, 255),
		# Wide open sky pocket between ZAPPY and the cloud horizon (y = 395..565)
		Vector2(95,  420), Vector2(215, 455), Vector2(345, 415), Vector2(475, 470),
		Vector2(605, 425), Vector2(735, 465), Vector2(875, 415), Vector2(985, 385),
		Vector2(150, 530), Vector2(310, 520), Vector2(455, 555), Vector2(565, 515),
		Vector2(685, 535), Vector2(915, 510),
		# Subtle stars in the open pocket around MenuDock
		Vector2(485, 625), Vector2(595, 610), Vector2(745, 790),
	]
	for i in range(star_points.size()):
		var pos := star_points[i]
		var kind: int = i % 4
		var sz: float = rng.randf_range(18.0, 28.0) if (i % 2 == 0) else rng.randf_range(11.0, 17.0)
		var cov: Vector3
		if i % 5 == 0:
			cov = Vector3(0.0, 0.0, 0.88)      # Accent sparkle
		elif i % 3 == 0:
			cov = Vector3(0.36, 0.42, 0.0)     # Plum overprint star
		else:
			cov = Vector3(0.0, 0.58, 0.0)      # Ink1 star
		_spawn_star_2d(bg_layer, pos, sz, kind, cov, rng.randf_range(0.0, TAU))

		if i % 3 == 0:
			var off := Vector2(rng.randf_range(-28.0, 28.0), rng.randf_range(-22.0, 22.0))
			if off.length() < 14.0:
				off = off.normalized() * 18.0
			_spawn_star_2d(bg_layer, pos + off, rng.randf_range(7.0, 11.0), 2, Vector3(0.0, 0.46, 0.0), rng.randf_range(0.0, TAU))

func _step_ornaments(dt: float) -> void:
	var mouse_vp := _mouse_to_vp(get_local_mouse_position())
	for item in _bob_items:
		var n: Control = item["node"]
		var base: Vector2 = item["base_pos"]
		var ph: float = float(item["phase"])
		var sp: float = float(item["speed"])
		var amp_mult := 4.5 if (_konami_active and not item.get("is_cloud", false)) else 1.0
		var bob_off := Vector2(
			cos(_ornament_time * sp * (3.5 if amp_mult > 1.0 else 0.7) + ph) * maxf(float(item["amp_x"]), 3.5 if amp_mult > 1.0 else 0.0) * amp_mult,
			sin(_ornament_time * sp * (3.5 if amp_mult > 1.0 else 1.0) + ph) * float(item["amp_y"]) * amp_mult
		)
		var push_off := Vector2.ZERO
		if item.get("is_cloud", false):
			var ctr := base + n.size * 0.5
			var diff := ctr - mouse_vp
			var dist := diff.length()
			var radius: float = float(item.get("push_radius", 210.0))
			var target_push := Vector2.ZERO
			if dist > 0.001 and dist < radius:
				var t := 1.0 - (dist / radius)
				target_push = (diff / dist) * (t * t * 24.0)
			var cur_push: Vector2 = item.get("push", Vector2.ZERO)
			cur_push = cur_push.lerp(target_push, clampf(dt * 8.0, 0.0, 1.0))
			item["push"] = cur_push
			push_off = cur_push
		n.position = base + bob_off + push_off

	for d in _drift_items:
		var n: Control = d["node"]
		var x := n.position.x + float(d["speed"]) * dt
		if float(d["speed"]) > 0.0 and x > 1120.0:
			x = -n.size.x - 40.0
		elif float(d["speed"]) < 0.0 and x < -n.size.x - 40.0:
			x = 1120.0
		var y := float(d["base_y"]) + sin(_ornament_time * 0.45 + float(d["phase"])) * float(d["bob"])
		n.position = Vector2(x, y)

func _apply_logo_style() -> void:
	var mat_ink := _get_riso_mat(COV_CELL_ODD, 0)
	var mat_yellow := _get_riso_mat(COV_CELL_EVEN, 0)
	var mode_names := ["LIGHT FACE / DARK SHADOW", "DARK FACE / LIGHT SHADOW"]
	print("[TitleScreen] Logo style: ", mode_names[_logo_style_mode])

	for part in _logo_parts:
		var shadow: Label = part["shadow"]
		var fg: Label = part["fg"]
		if _logo_style_mode == 0:
			shadow.material = mat_ink
			fg.material = mat_yellow
		else:
			shadow.material = mat_yellow
			fg.material = mat_ink

# --- Interactive Dev Cloud Composer (Toggle with E) ---
func _toggle_edit_mode() -> void:
	_edit_mode = not _edit_mode
	_drag_rec = {}
	if _edit_hud:
		_edit_hud.visible = _edit_mode
		_update_edit_hud("")
	print("[CloudComposer] Edit Mode: ", "ON" if _edit_mode else "OFF")

func _update_edit_hud(extra: String) -> void:
	if not _edit_hud:
		return
	var base := "CLOUD COMPOSER [E:Exit] | Drag:Move | Scroll:Size | 1/2/3:Layer | [/]:Order | Q:Tone | W:Shape | S:Stars | N:New | Del:Remove | F9:Save"
	_edit_hud.text = base if extra.is_empty() else ("%s\n%s" % [base, extra])

func _mouse_to_vp(pos: Vector2) -> Vector2:
	if not _vp or size.x <= 0.0 or size.y <= 0.0:
		return pos
	return Vector2(pos.x * float(_vp.size.x) / size.x, pos.y * float(_vp.size.y) / size.y)

func _pick_cloud_at(vp_pos: Vector2) -> Dictionary:
	var layers: Array[Control] = [_cover_layer, _fg_layer, _bg_layer]
	for layer in layers:
		if not layer:
			continue
		for i in range(layer.get_child_count() - 1, -1, -1):
			var child := layer.get_child(i)
			if not (child is ColorRect):
				continue
			for rec in _cloud_records:
				if rec["node"] == child:
					var r: Rect2 = child.get_rect()
					if r.has_point(vp_pos):
						var rel: Vector2 = (vp_pos - r.get_center()) / (r.size * 0.5)
						if rel.length_squared() <= 1.05:
							return rec
					break
	return {}

func _apply_cloud_rec(rec: Dictionary) -> void:
	var rect: ColorRect = rec["node"]
	var mat: ShaderMaterial = rec["mat"]
	var v: int = int(rec["variant"])
	var aspect: float = 1.48 if v == 4 else (2.10 if v == 5 else (2.05 if v == 1 else (1.55 if v == 3 else 1.82)))
	var w: float = float(rec["width"])
	var sz := Vector2(w, w / aspect)
	var ctr: Vector2 = rec["center"]
	rect.size = sz
	rect.position = ctr - sz * 0.5

	var tone := _cloud_tone_2d(int(rec["tone"]))
	mat.set_shader_parameter("ink_cov", tone[0])
	mat.set_shader_parameter("band_cov", tone[1])
	mat.set_shader_parameter("aspect", aspect)
	mat.set_shader_parameter("variant", v)
	mat.set_shader_parameter("has_stars", int(rec["has_stars"]))

	var bob_entry: Dictionary = rec["bob_entry"]
	if not bob_entry.is_empty():
		bob_entry["base_pos"] = rect.position

func _move_cloud_layer(rec: Dictionary, target_layer: String) -> void:
	var dst: Control = _bg_layer if target_layer == "bg" else (_fg_layer if target_layer == "fg" else _cover_layer)
	var rect: ColorRect = rec["node"]
	if rect.get_parent() != dst:
		rect.get_parent().remove_child(rect)
		dst.add_child(rect)
	rec["layer"] = target_layer
	_update_edit_hud("Layer -> %s  |  pos=(%d, %d)  w=%d  tone=%d  shape=%d" % [target_layer.to_upper(), int(rec["center"].x), int(rec["center"].y), int(rec["width"]), int(rec["tone"]), int(rec["variant"])])

func _delete_cloud_rec(rec: Dictionary) -> void:
	var rect: ColorRect = rec["node"]
	var bob_entry: Dictionary = rec["bob_entry"]
	if not bob_entry.is_empty():
		_bob_items.erase(bob_entry)
	for d_idx in range(_drift_items.size() - 1, -1, -1):
		if _drift_items[d_idx]["node"] == rect:
			_drift_items.remove_at(d_idx)
	_cloud_records.erase(rec)
	rect.queue_free()
	if _drag_rec == rec:
		_drag_rec = {}
	_update_edit_hud("Deleted cloud (%d remaining)" % _cloud_records.size())

func _input(event: InputEvent) -> void:
	if not _edit_mode:
		return
	var vp_pos := _mouse_to_vp(get_local_mouse_position())

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				var hit := _pick_cloud_at(vp_pos)
				if not hit.is_empty():
					_drag_rec = hit
					_drag_offset = Vector2(hit["center"]) - vp_pos
					_update_edit_hud("Grabbed [%s] pos=(%d, %d) w=%d tone=%d shape=%d" % [str(hit["layer"]).to_upper(), int(hit["center"].x), int(hit["center"].y), int(hit["width"]), int(hit["tone"]), int(hit["variant"])])
					get_viewport().set_input_as_handled()
			else:
				_drag_rec = {}
		elif event.pressed and (event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var target := _drag_rec if not _drag_rec.is_empty() else _pick_cloud_at(vp_pos)
			if not target.is_empty():
				var delta_w := 24.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -24.0
				target["width"] = clampf(float(target["width"]) + delta_w, 100.0, 900.0)
				_apply_cloud_rec(target)
				_update_edit_hud("Width -> %d" % int(target["width"]))
				get_viewport().set_input_as_handled()

	elif event is InputEventMouseMotion and not _drag_rec.is_empty():
		_drag_rec["center"] = vp_pos + _drag_offset
		_apply_cloud_rec(_drag_rec)
		_update_edit_hud("Moving [%s] pos=(%d, %d) w=%d" % [str(_drag_rec["layer"]).to_upper(), int(_drag_rec["center"].x), int(_drag_rec["center"].y), int(_drag_rec["width"])])
		get_viewport().set_input_as_handled()

	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_N:
			_next_spawn_seed += 7.3
			_spawn_cloud_2d(_bg_layer, vp_pos, 320.0, 0, _next_spawn_seed, 0, 1, 3.5, 0.34, 0.0)
			_update_edit_hud("Spawned new cloud at (%d, %d)" % [int(vp_pos.x), int(vp_pos.y)])
			get_viewport().set_input_as_handled()
			return

		var target := _drag_rec if not _drag_rec.is_empty() else _pick_cloud_at(vp_pos)
		if target.is_empty():
			return

		match event.keycode:
			KEY_1:
				_move_cloud_layer(target, "bg")
				get_viewport().set_input_as_handled()
			KEY_2:
				_move_cloud_layer(target, "fg")
				get_viewport().set_input_as_handled()
			KEY_3:
				_move_cloud_layer(target, "cover")
				get_viewport().set_input_as_handled()
			KEY_Q:
				target["tone"] = (int(target["tone"]) + 1) % 6
				_apply_cloud_rec(target)
				_update_edit_hud("Tone -> %d" % int(target["tone"]))
				get_viewport().set_input_as_handled()
			KEY_W:
				target["variant"] = (int(target["variant"]) + 1) % 6
				_apply_cloud_rec(target)
				_update_edit_hud("Shape -> %d" % int(target["variant"]))
				get_viewport().set_input_as_handled()
			KEY_S:
				target["has_stars"] = 1 - int(target["has_stars"])
				_apply_cloud_rec(target)
				_update_edit_hud("Stars -> %s" % ("ON" if int(target["has_stars"]) == 1 else "OFF"))
				get_viewport().set_input_as_handled()
			KEY_BRACKETLEFT:
				var n: Control = target["node"]
				n.get_parent().move_child(n, maxi(0, n.get_index() - 1))
				_update_edit_hud("Sent backward (idx=%d)" % n.get_index())
				get_viewport().set_input_as_handled()
			KEY_BRACKETRIGHT:
				var n: Control = target["node"]
				n.get_parent().move_child(n, mini(n.get_parent().get_child_count() - 1, n.get_index() + 1))
				_update_edit_hud("Brought forward (idx=%d)" % n.get_index())
				get_viewport().set_input_as_handled()
			KEY_DELETE, KEY_BACKSPACE:
				_delete_cloud_rec(target)
				get_viewport().set_input_as_handled()

func _export_cloud_layout() -> void:
	var out: Array[Dictionary] = []
	var layers: Array = [["bg", _bg_layer], ["fg", _fg_layer], ["cover", _cover_layer]]
	for pair in layers:
		var lname: String = pair[0]
		var lnode: Control = pair[1]
		if not lnode:
			continue
		for child in lnode.get_children():
			for rec in _cloud_records:
				if rec["node"] == child:
					out.append({
						"layer": lname,
						"x": snappedf(float(rec["center"].x), 1.0),
						"y": snappedf(float(rec["center"].y), 1.0),
						"w": snappedf(float(rec["width"]), 1.0),
						"variant": int(rec["variant"]),
						"seed": snappedf(float(rec["seed"]), 0.1),
						"tone": int(rec["tone"]),
						"has_stars": int(rec["has_stars"]),
					})
					break

	var dir_path := ProjectSettings.globalize_path("res://captures")
	DirAccess.make_dir_recursive_absolute(dir_path)
	var full_path := dir_path.path_join("cloud_layout.json")
	var f := FileAccess.open(full_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(out, "  "))
		f.close()
		print("[CloudComposer] Saved %d clouds -> %s" % [out.size(), full_path])
		if _edit_mode:
			_update_edit_hud("SAVED %d clouds to captures/cloud_layout.json!" % out.size())
	else:
		push_error("[CloudComposer] Failed to write: " + full_path)


func _wire_hover_hint(ctrl: Control, desc: String) -> void:
	ctrl.mouse_entered.connect(func():
		_hover_hint = desc
		_refresh_status_label()
	)
	ctrl.mouse_exited.connect(func():
		if _hover_hint == desc:
			_hover_hint = ""
			_refresh_status_label()
	)

func _set_status_text(msg: String) -> void:
	_status_text = msg
	_refresh_status_label()

func _refresh_status_label() -> void:
	if not status_label:
		return
	status_label.text = _hover_hint if not _hover_hint.is_empty() else _status_text

func _init_type_sfx() -> void:
	var sample_rate := 22050
	var num_samples := int(sample_rate * 0.024)
	var data := PackedByteArray()
	data.resize(num_samples * 2)
	for i in range(num_samples):
		var t := float(i) / float(sample_rate)
		var env := exp(-t * 170.0)
		var tone := sin(TAU * 1350.0 * t) * 0.55 + sin(TAU * 2900.0 * t) * 0.30
		var s := int(clampf(tone * env * 0.45, -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, s)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.data = data

	_type_sfx_player = AudioStreamPlayer.new()
	_type_sfx_player.stream = wav
	_type_sfx_player.volume_db = -8.0
	add_child(_type_sfx_player)

func _play_type_sfx() -> void:
	if not _type_sfx_player:
		return
	if SoundManager.get("muted") == true:
		return
	_type_sfx_player.pitch_scale = randf_range(0.92, 1.10)
	_type_sfx_player.play()

func _init_drone_synth() -> void:
	_drone_mix_rate = float(AudioServer.get_mix_rate())
	if _drone_mix_rate <= 0.0:
		_drone_mix_rate = 44100.0

	var gen := AudioStreamGenerator.new()
	gen.mix_rate = _drone_mix_rate
	gen.buffer_length = 0.12

	_drone_player = AudioStreamPlayer.new()
	_drone_player.stream = gen
	_drone_player.volume_db = -12.0
	add_child(_drone_player)
	_drone_player.play()
	_drone_playback = _drone_player.get_stream_playback() as AudioStreamGeneratorPlayback

func _play_konami_drone(step_idx: int) -> void:
	if step_idx >= 0 and step_idx < _konami_voice_targets.size():
		_konami_voice_targets[step_idx] = 1.0

func _stop_konami_drones() -> void:
	for i in range(_konami_voice_targets.size()):
		_konami_voice_targets[i] = 0.0

func _sync_bg_drones_mute() -> void:
	pass # Handled smoothly inside _step_drone_synth()

func _step_drone_synth(delta: float) -> void:
	if not _drone_playback:
		return
	_bg_drone_time += delta
	var frames := _drone_playback.get_frames_available()
	if frames <= 0:
		return

	var is_muted: bool = (SoundManager.get("muted") == true)
	var bg_freqs: Array[float] = [65.41, 98.00, 146.83]
	var bg_rates: Array[float] = [0.23, 0.31, 0.19]
	var bg_amps: Array[float] = [0.16, 0.12, 0.09]
	var k_freqs: Array[float] = [110.0, 130.81, 164.81, 196.0, 220.0, 261.63, 329.63, 392.0, 440.0, 523.25]
	var inv_sr := 1.0 / _drone_mix_rate
	var ramp := clampf(delta * 18.0, 0.0, 1.0)

	# Smoothly ramp Konami voice gains so starting/stopping never pops
	for k in range(10):
		var tgt := 0.0 if is_muted else _konami_voice_targets[k]
		_konami_voice_gains[k] = lerpf(_konami_voice_gains[k], tgt, ramp)

	# Precompute slow breathing multipliers for the 3 background voices
	var bg_mults: Array[float] = [0.0, 0.0, 0.0]
	if not is_muted:
		for b in range(3):
			bg_mults[b] = bg_amps[b] * (0.78 + 0.22 * sin(_bg_drone_time * bg_rates[b] + float(b) * 2.1))

	for _f in range(frames):
		var sample := 0.0
		if not is_muted:
			for b in range(3):
				var ph := _bg_phases[b]
				sample += (sin(ph) * 0.78 + sin(ph * 2.0) * 0.16 + sin(ph * 3.0) * 0.06) * bg_mults[b]
				ph += TAU * bg_freqs[b] * inv_sr
				if ph >= TAU:
					ph -= TAU
				_bg_phases[b] = ph

		for k in range(10):
			var g := _konami_voice_gains[k]
			if g > 0.0005:
				var ph := _konami_phases[k]
				sample += (sin(ph) * 0.65 + sin(ph * 2.0) * 0.22 + sin(ph * 3.0) * 0.13) * (0.085 * g)
				ph += TAU * k_freqs[k] * inv_sr
				if ph >= TAU:
					ph -= TAU
				_konami_phases[k] = ph

		# Soft saturation for guaranteed zero-clipping headroom
		var out_s := tanh(sample)
		_drone_playback.push_frame(Vector2(out_s, out_s))

func _check_konami(keycode: int) -> void:
	if _konami_active:
		return
	if keycode == KONAMI_SEQ[_konami_idx]:
		_play_konami_drone(_konami_idx)
		_konami_idx += 1
		if _konami_idx >= KONAMI_SEQ.size():
			_konami_idx = 0
			_on_konami_code()
	elif keycode == KONAMI_SEQ[0]:
		_stop_konami_drones()
		_play_konami_drone(0)
		_konami_idx = 1
	else:
		if _konami_idx > 0:
			_stop_konami_drones()
		_konami_idx = 0

func _on_konami_code() -> void:
	print("[TitleScreen] KONAMI CODE ACTIVATED!")
	_konami_active = true
	_konami_timer = 7.0
	_konami_palette_accum = 0.0
	_konami_burst_accum = 0.0
	_konami_cycle_palette()
	_spawn_firework_burst(Vector2(280.0, 260.0))
	_spawn_firework_burst(Vector2(800.0, 260.0))

func _konami_cycle_palette() -> void:
	ColorManager.next_palette()

func _spawn_firework_burst(origin: Vector2) -> void:
	if not _cover_layer or not _star_shader_2d:
		return
	_play_firework_chime()
	var count := randi_range(10, 14)
	for i in range(count):
		var angle := (TAU * float(i) / float(count)) + randf_range(-0.22, 0.22)
		var speed := randf_range(120.0, 310.0)
		var kind := randi_range(0, 3)
		var sz := randf_range(16.0, 34.0)
		var cov: Vector3
		match i % 3:
			0: cov = Vector3(0.0, 0.0, 0.92)
			1: cov = Vector3(0.0, 0.65, 0.0)
			_: cov = Vector3(0.45, 0.50, 0.0)

		var mat := ShaderMaterial.new()
		mat.shader = _star_shader_2d
		mat.set_shader_parameter("star_cov", cov)
		mat.set_shader_parameter("star_kind", kind)

		var rect := ColorRect.new()
		rect.size = Vector2(sz, sz)
		rect.pivot_offset = rect.size * 0.5
		rect.position = origin - rect.size * 0.5
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.material = mat
		_cover_layer.add_child(rect)

		_firework_stars.append({
			"node": rect,
			"pos": origin,
			"vel": Vector2(cos(angle), sin(angle)) * speed + Vector2(0.0, -55.0),
			"life": 0.0,
			"max_life": randf_range(0.65, 1.15),
			"spin": randf_range(-5.0, 5.0),
		})

func _step_konami_celebration(delta: float) -> void:
	_konami_timer -= delta
	_konami_palette_accum += delta
	_konami_burst_accum += delta

	if _konami_palette_accum >= 0.38:
		_konami_palette_accum = 0.0
		_konami_cycle_palette()

	if _konami_burst_accum >= 0.34 and _konami_timer > 0.5:
		_konami_burst_accum = 0.0
		_spawn_firework_burst(Vector2(randf_range(130.0, 950.0), randf_range(95.0, 620.0)))

	for i in range(_firework_stars.size() - 1, -1, -1):
		var fw: Dictionary = _firework_stars[i]
		fw["life"] = float(fw["life"]) + delta
		var t: float = float(fw["life"]) / float(fw["max_life"])
		var n: ColorRect = fw["node"]
		if t >= 1.0:
			n.queue_free()
			_firework_stars.remove_at(i)
			continue
		var vel: Vector2 = fw["vel"]
		vel.y += 190.0 * delta
		vel *= pow(0.985, delta * 60.0)
		fw["vel"] = vel
		var pos: Vector2 = Vector2(fw["pos"]) + vel * delta
		fw["pos"] = pos
		n.position = pos - n.size * 0.5
		n.rotation += float(fw["spin"]) * delta
		var s := clampf(1.0 - t * 0.85, 0.15, 1.0)
		n.scale = Vector2(s, s)

	if _konami_timer <= 0.0:
		_konami_active = false
		_stop_konami_drones()
		for fw in _firework_stars:
			var n: ColorRect = fw["node"]
			if is_instance_valid(n):
				n.queue_free()
		_firework_stars.clear()
		_set_status_text("")

func _init_konami_chimes() -> void:
	# Bright high-register pentatonic bell chimes (C6..G7)
	var freqs: Array[float] = [1046.50, 1174.66, 1318.51, 1567.98, 1760.00, 2093.00, 2349.32]
	var sample_rate := 22050
	var duration := 0.42
	var num_samples := int(sample_rate * duration)
	for f in freqs:
		var data := PackedByteArray()
		data.resize(num_samples * 2)
		for i in range(num_samples):
			var t := float(i) / float(sample_rate)
			var attack := minf(1.0, t / 0.004)
			var env1 := exp(-t * 7.5)
			var env2 := exp(-t * 14.0)
			var bell := sin(TAU * f * t) * 0.62 * env1 				+ sin(TAU * f * 2.0 * t) * 0.24 * env2 				+ sin(TAU * f * 3.015 * t) * 0.14 * env2
			var s := int(clampf(bell * attack * 0.42, -1.0, 1.0) * 32767.0)
			data.encode_s16(i * 2, s)
		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_16_BITS
		wav.mix_rate = sample_rate
		wav.stereo = false
		wav.data = data

		var player := AudioStreamPlayer.new()
		player.stream = wav
		player.volume_db = -10.0
		add_child(player)
		_konami_chime_players.append(player)

func _play_firework_chime() -> void:
	if _konami_chime_players.is_empty():
		return
	if SoundManager.get("muted") == true:
		return
	var idx := randi() % _konami_chime_players.size()
	if idx == _last_chime_idx and _konami_chime_players.size() > 1:
		idx = (idx + 1 + randi() % (_konami_chime_players.size() - 1)) % _konami_chime_players.size()
	_last_chime_idx = idx
	var player := _konami_chime_players[idx]
	player.pitch_scale = randf_range(0.98, 1.03)
	player.play()

# --- Pass 3: Options & About Panels (P cycles Modal / In-Place / Hybrid) ---
func _make_riso_card(title_text: String, font_bold: Font, mat_direct: Material, close_cb: Callable) -> Dictionary:
	var c_ink := Color(COV_CELL_ODD.x, COV_CELL_ODD.y, COV_CELL_ODD.z, 1.0)
	var c_accent := Color(COV_CELL_EVEN.x, COV_CELL_EVEN.y, COV_CELL_EVEN.z, 1.0)
	var c_paper := Color(0.0, 0.0, 0.0, 1.0)

	var card := PanelContainer.new()
	card.visible = false
	card.material = mat_direct
	var sb := StyleBoxFlat.new()
	sb.bg_color = c_paper
	sb.border_color = c_ink
	sb.set_border_width_all(2)
	sb.set_content_margin_all(0)
	sb.shadow_color = c_ink
	sb.shadow_size = 1
	sb.shadow_offset = Vector2(5.0, 5.0)
	card.add_theme_stylebox_override("panel", sb)

	var outer_vb := VBoxContainer.new()
	outer_vb.add_theme_constant_override("separation", 0)
	card.add_child(outer_vb)

	# Dark ink header bar with accent title + [ X ] close button
	var hdr_panel := PanelContainer.new()
	hdr_panel.material = mat_direct
	var hdr_sb := StyleBoxFlat.new()
	hdr_sb.bg_color = c_ink
	hdr_sb.set_content_margin_all(8)
	hdr_panel.add_theme_stylebox_override("panel", hdr_sb)
	outer_vb.add_child(hdr_panel)

	var hdr_row := HBoxContainer.new()
	hdr_panel.add_child(hdr_row)

	var title_lbl := Label.new()
	title_lbl.text = title_text
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_lbl.material = mat_direct
	if font_bold:
		title_lbl.add_theme_font_override("font", font_bold)
	title_lbl.add_theme_font_size_override("font_size", 15)
	title_lbl.add_theme_color_override("font_color", c_accent)
	hdr_row.add_child(title_lbl)

	var close_btn := _make_riso_btn("X", font_bold, mat_direct, true)
	close_btn.custom_minimum_size = Vector2(30.0, 26.0)
	close_btn.add_theme_font_size_override("font_size", 13)
	close_btn.pressed.connect(close_cb)
	hdr_row.add_child(close_btn)

	var body_margin := MarginContainer.new()
	body_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_margin.add_theme_constant_override("margin_left", 16)
	body_margin.add_theme_constant_override("margin_right", 16)
	body_margin.add_theme_constant_override("margin_top", 14)
	body_margin.add_theme_constant_override("margin_bottom", 14)
	outer_vb.add_child(body_margin)

	var body_vb := VBoxContainer.new()
	body_vb.add_theme_constant_override("separation", 10)
	body_margin.add_child(body_vb)

	return {"card": card, "body": body_vb}

func _build_options_and_about_panels(font_bold: Font, font_med: Font, mat_direct: Material) -> void:
	var c_ink := Color(COV_CELL_ODD.x, COV_CELL_ODD.y, COV_CELL_ODD.z, 1.0)

	# Click-outside catcher for modal mode
	_panel_scrim = ColorRect.new()
	_panel_scrim.visible = false
	_panel_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel_scrim.color = Color(0.0, 0.0, 0.0, 0.0)
	_panel_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel_scrim.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_close_panels()
	)
	_panel_layer.add_child(_panel_scrim)

	# --- OPTIONS CARD ---
	var opt_pack := _make_riso_card("OPTIONS", font_bold, mat_direct, _close_panels)
	_options_card = opt_pack["card"]
	_options_card.custom_minimum_size = Vector2(360.0, 215.0)
	var opt_body: VBoxContainer = opt_pack["body"]
	_panel_layer.add_child(_options_card)

	# Palette stepper row
	var pal_row := HBoxContainer.new()
	pal_row.add_theme_constant_override("separation", 8)
	opt_body.add_child(pal_row)

	var pal_lbl := Label.new()
	pal_lbl.text = "PALETTE"
	pal_lbl.custom_minimum_size = Vector2(90.0, 34.0)
	pal_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pal_lbl.material = mat_direct
	if font_bold:
		pal_lbl.add_theme_font_override("font", font_bold)
	pal_lbl.add_theme_font_size_override("font_size", 13)
	pal_lbl.add_theme_color_override("font_color", c_ink)
	pal_row.add_child(pal_lbl)

	var prev_pal := _make_riso_btn("<", font_bold, mat_direct, false)
	prev_pal.custom_minimum_size = Vector2(34.0, 34.0)
	prev_pal.pressed.connect(func():
		ColorManager.prev_palette()
		_refresh_options_labels()
	)
	pal_row.add_child(prev_pal)

	_palette_val_lbl = Label.new()
	_palette_val_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_palette_val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_palette_val_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_palette_val_lbl.material = mat_direct
	if font_med:
		_palette_val_lbl.add_theme_font_override("font", font_med)
	_palette_val_lbl.add_theme_font_size_override("font_size", 13)
	_palette_val_lbl.add_theme_color_override("font_color", c_ink)
	pal_row.add_child(_palette_val_lbl)

	var next_pal := _make_riso_btn(">", font_bold, mat_direct, false)
	next_pal.custom_minimum_size = Vector2(34.0, 34.0)
	next_pal.pressed.connect(func():
		ColorManager.next_palette()
		_refresh_options_labels()
	)
	pal_row.add_child(next_pal)

	# Audio mute row
	var aud_row := HBoxContainer.new()
	aud_row.add_theme_constant_override("separation", 8)
	opt_body.add_child(aud_row)

	var aud_lbl := Label.new()
	aud_lbl.text = "AUDIO"
	aud_lbl.custom_minimum_size = Vector2(90.0, 34.0)
	aud_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	aud_lbl.material = mat_direct
	if font_bold:
		aud_lbl.add_theme_font_override("font", font_bold)
	aud_lbl.add_theme_font_size_override("font_size", 13)
	aud_lbl.add_theme_color_override("font_color", c_ink)
	aud_row.add_child(aud_lbl)

	_mute_val_btn = _make_riso_btn("ON", font_bold, mat_direct, false)
	_mute_val_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mute_val_btn.custom_minimum_size = Vector2(0.0, 34.0)
	_mute_val_btn.pressed.connect(func():
		SoundManager.toggle_mute()
		_sync_bg_drones_mute()
		_refresh_options_labels()
	)
	aud_row.add_child(_mute_val_btn)

	# Display mode row
	var dsp_row := HBoxContainer.new()
	dsp_row.add_theme_constant_override("separation", 8)
	opt_body.add_child(dsp_row)

	var dsp_lbl := Label.new()
	dsp_lbl.text = "DISPLAY"
	dsp_lbl.custom_minimum_size = Vector2(90.0, 34.0)
	dsp_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dsp_lbl.material = mat_direct
	if font_bold:
		dsp_lbl.add_theme_font_override("font", font_bold)
	dsp_lbl.add_theme_font_size_override("font_size", 13)
	dsp_lbl.add_theme_color_override("font_color", c_ink)
	dsp_row.add_child(dsp_lbl)

	_display_val_btn = _make_riso_btn("WINDOWED", font_bold, mat_direct, false)
	_display_val_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_display_val_btn.custom_minimum_size = Vector2(0.0, 34.0)
	_display_val_btn.pressed.connect(func():
		var is_fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		_set_fullscreen_pillarboxed(not is_fs)
		_refresh_options_labels()
	)
	dsp_row.add_child(_display_val_btn)

	# --- ABOUT CARD ---
	var abt_pack := _make_riso_card("ABOUT ZAPPY", font_bold, mat_direct, _close_panels)
	_about_card = abt_pack["card"]
	_about_card.custom_minimum_size = Vector2(380.0, 224.0)
	var abt_body: VBoxContainer = abt_pack["body"]
	_panel_layer.add_child(_about_card)

	var pitch := Label.new()
	pitch.text = "TRANTORIAN'S GUIDE TO ASCENSION\n\nWatch autonomous AI teams gather resources, coordinate incantations, and race to level 8 across a Risograph cosmic voyage."
	pitch.custom_minimum_size = Vector2(348.0, 0.0)
	pitch.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pitch.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pitch.material = mat_direct
	if font_med:
		pitch.add_theme_font_override("font", font_med)
	pitch.add_theme_font_size_override("font_size", 13)
	pitch.add_theme_color_override("font_color", c_ink)
	abt_body.add_child(pitch)

	var links_row := HBoxContainer.new()
	links_row.add_theme_constant_override("separation", 8)
	abt_body.add_child(links_row)

	var link_specs: Array = [
		["GITHUB REPO", "https://github.com/hugomgris/zappy"],
		["DEVLOGS", "https://example.com/zappy-devlogs"],
		["PERSONAL PAGE", "https://linktr.ee/hugomgris"],
	]
	for spec in link_specs:
		var lbtn := _make_riso_btn(spec[0], font_bold, mat_direct, false)
		lbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbtn.custom_minimum_size = Vector2(0.0, 32.0)
		lbtn.add_theme_font_size_override("font_size", 11)
		var url: String = spec[1]
		lbtn.pressed.connect(func(): OS.shell_open(url))
		links_row.add_child(lbtn)

	_refresh_options_labels()

func _get_active_palette_label() -> String:
	for m in ["get_current_palette_name", "get_palette_name", "get_active_palette_name"]:
		if ColorManager.has_method(m):
			var v := str(ColorManager.call(m))
			if not v.is_empty():
				return v.replace("_", " ").to_upper()
	for prop in ["current_palette_name", "palette_name", "active_palette_name"]:
		var v = ColorManager.get(prop)
		if v != null and not str(v).is_empty():
			return str(v).replace("_", " ").to_upper()
	var pal = ColorManager.get("current_palette")
	if pal is Dictionary and pal.has("name"):
		return str(pal["name"]).replace("_", " ").to_upper()
	var pals = ColorManager.get("palettes")
	if pals == null:
		pals = ColorManager.get("PALETTES")
	var idx = ColorManager.get("current_index")
	if idx == null:
		idx = ColorManager.get("palette_index")
	if pals is Array and idx != null and int(idx) >= 0 and int(idx) < pals.size():
		var item = pals[int(idx)]
		if item is Dictionary and item.has("name"):
			return str(item["name"]).replace("_", " ").to_upper()
		return str(item).replace("_", " ").to_upper()
	return "PALETTE"

func _refresh_options_labels() -> void:
	if _palette_val_lbl:
		_palette_val_lbl.text = _get_active_palette_label()
	if _mute_val_btn:
		_mute_val_btn.text = "MUTED" if (SoundManager.get("muted") == true) else "ON"
	if _display_val_btn:
		var is_fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		_display_val_btn.text = "FULLSCREEN" if is_fs else "WINDOWED"

func _toggle_panel(which: String) -> void:
	if _active_panel == which:
		_close_panels()
		return
	_active_panel = which
	_refresh_options_labels()
	_apply_panel_presentation()

func _close_panels() -> void:
	_active_panel = ""
	if _options_card:
		_options_card.visible = false
	if _about_card:
		_about_card.visible = false
	if _panel_scrim:
		_panel_scrim.visible = false
	if _menu_center:
		_menu_center.visible = true

func _apply_panel_presentation() -> void:
	if _active_panel.is_empty():
		_close_panels()
		return
	var card: PanelContainer = _options_card if _active_panel == "options" else _about_card
	var other: PanelContainer = _about_card if _active_panel == "options" else _options_card
	if other:
		other.visible = false
	if not card:
		return

	card.visible = true
	if _menu_center:
		_menu_center.visible = false
	if _panel_scrim:
		_panel_scrim.visible = false
	var w := 380.0 if _active_panel == "about" else 360.0
	var h := 215.0 if _active_panel == "options" else 224.0
	card.size = Vector2(w, h)
	card.position = Vector2((1080.0 - w) * 0.5, 620.0)

func _set_fullscreen_pillarboxed(enable: bool) -> void:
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
