extends Node3D

const ANIM_FPS := 12.0

const BILLBOARD_CLOUD_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

uniform vec3 ink_cov = vec3(0.0, 0.33, 0.0);
uniform vec3 band_cov = vec3(0.0, 0.48, 0.0);
uniform float seed = 1.0;
uniform float aspect = 1.9;
uniform int variant = 0;
uniform int has_stars = 1;
uniform vec3 board_center = vec3(0.0);
uniform float board_radius = 10.0;

varying vec3 v_world_pos;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec3 srgb_to_linear(vec3 c) {
	if (OUTPUT_IS_SRGB) {
		return c;
	}
	vec3 lo = c / 12.92;
	vec3 hi = pow((c + 0.055) / 1.055, vec3(2.4));
	return mix(lo, hi, greaterThanEqual(c, vec3(0.04045)));
}

float bayer4(vec2 frag_xy) {
	ivec2 p = ivec2(mod(floor(frag_xy), 4.0));
	int idx = p.y * 4 + p.x;
	const float m[16] = float[16](
		0.0/16.0,  8.0/16.0,  2.0/16.0, 10.0/16.0,
		12.0/16.0, 4.0/16.0, 14.0/16.0,  6.0/16.0,
		3.0/16.0, 11.0/16.0,  1.0/16.0,  9.0/16.0,
		15.0/16.0, 7.0/16.0, 13.0/16.0,  5.0/16.0
	);
	return m[idx];
}

void vertex() {
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	vec3 right_w = INV_VIEW_MATRIX[0].xyz * sx;
	vec3 up_w = INV_VIEW_MATRIX[1].xyz * sy;
	v_world_pos = MODEL_MATRIX[3].xyz + right_w * VERTEX.x + up_w * VERTEX.y;

	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0],
		INV_VIEW_MATRIX[1],
		INV_VIEW_MATRIX[2],
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(sx, 0.0, 0.0, 0.0),
		vec4(0.0, sy, 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0)
	);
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
	} else {
		d = min(d, length(q - vec2(-0.56, -0.06)) - 0.32);
		d = min(d, length(q - vec2(-0.12 + j1,  0.16)) - 0.44);
		d = min(d, length(q - vec2( 0.38 + j2,  0.04)) - 0.38);
		d = min(d, length(q - vec2(-0.26 + j3, -0.22)) - 0.35);
		d = min(d, length(q - vec2( 0.24 + j1, -0.20)) - 0.33);
		d = min(d, length(q - vec2( 0.68, -0.10)) - 0.25);
	}

	return d;
}

void fragment() {
	vec2 q = vec2((UV.x * 2.0 - 1.0) * aspect, 1.0 - UV.y * 2.0);

	float d = cloud_sdf(q, variant, seed);
	if (d > 0.0) {
		discard;
	}

	// Screen-space see-through stipple veil whenever a cloud sits in front of the board
	vec3 view_fwd = normalize(-INV_VIEW_MATRIX[2].xyz);
	vec3 rel = v_world_pos - board_center;
	float depth_along_ray = dot(rel, view_fwd);

	if (depth_along_ray < board_radius * 0.18) {
		vec3 perp = rel - view_fwd * depth_along_ray;
		float radial = length(perp) / max(board_radius, 0.001);
		if (radial < 1.05) {
			float front_factor = smoothstep(board_radius * 0.18, -board_radius * 0.22, depth_along_ray);
			float rim_factor = 1.0 - smoothstep(0.60, 1.05, radial);
			float keep_prob = mix(1.0, 0.26, front_factor * rim_factor);
			if (bayer4(FRAGCOORD.xy) >= keep_prob) {
				discard;
			}
		}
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

		float center_d = cloud_sdf(star_center_q, variant, seed);
		if (center_d < -0.15) {
			float rnd = hash12(cell_id + seed);
			vec2 cd = f - jitter;

			if (rnd < 0.15) {
				float r = 0.17 + 0.06 * hash12(cell_id + 4.1);
				vec2 aq = abs(cd) / r;
				if (pow(aq.x, 0.62) + pow(aq.y, 0.62) < 1.0) cutout = true;
			} else if (rnd < 0.32) {
				float r = 0.13 + 0.05 * hash12(cell_id + 8.7);
				float w = 0.030;
				if ((abs(cd.x) < w && abs(cd.y) < r) || (abs(cd.y) < w && abs(cd.x) < r)) {
					cutout = true;
				}
			} else if (rnd < 0.56) {
				float r = 0.048 + 0.034 * hash12(cell_id + 15.2);
				if (length(cd) < r) cutout = true;
			}
		}
	}

	vec3 out_cov = cutout ? vec3(0.0) : (in_lower_band ? band_cov : ink_cov);
	ALBEDO = srgb_to_linear(out_cov);
}
"""

const BILLBOARD_STAR_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

uniform vec3 star_cov = vec3(0.0, 0.46, 0.0);
uniform int star_kind = 0;
uniform float zoom_scale = 1.0;
uniform vec3 board_center = vec3(0.0);
uniform float board_radius = 10.0;

varying vec3 v_world_pos;

vec3 srgb_to_linear(vec3 c) {
	if (OUTPUT_IS_SRGB) {
		return c;
	}
	vec3 lo = c / 12.92;
	vec3 hi = pow((c + 0.055) / 1.055, vec3(2.4));
	return mix(lo, hi, greaterThanEqual(c, vec3(0.04045)));
}

float bayer4(vec2 frag_xy) {
	ivec2 p = ivec2(mod(floor(frag_xy), 4.0));
	int idx = p.y * 4 + p.x;
	const float m[16] = float[16](
		0.0/16.0,  8.0/16.0,  2.0/16.0, 10.0/16.0,
		12.0/16.0, 4.0/16.0, 14.0/16.0,  6.0/16.0,
		3.0/16.0, 11.0/16.0,  1.0/16.0,  9.0/16.0,
		15.0/16.0, 7.0/16.0, 13.0/16.0,  5.0/16.0
	);
	return m[idx];
}

void vertex() {
	float sx = length(MODEL_MATRIX[0].xyz) * zoom_scale;
	float sy = length(MODEL_MATRIX[1].xyz) * zoom_scale;
	vec3 right_w = INV_VIEW_MATRIX[0].xyz * sx;
	vec3 up_w = INV_VIEW_MATRIX[1].xyz * sy;
	v_world_pos = MODEL_MATRIX[3].xyz + right_w * VERTEX.x + up_w * VERTEX.y;

	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0],
		INV_VIEW_MATRIX[1],
		INV_VIEW_MATRIX[2],
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(sx, 0.0, 0.0, 0.0),
		vec4(0.0, sy, 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0)
	);
}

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

	vec3 view_fwd = normalize(-INV_VIEW_MATRIX[2].xyz);
	vec3 rel = v_world_pos - board_center;
	float depth_along_ray = dot(rel, view_fwd);
	if (depth_along_ray < board_radius * 0.18) {
		vec3 perp = rel - view_fwd * depth_along_ray;
		float radial = length(perp) / max(board_radius, 0.001);
		if (radial < 1.05) {
			float front_factor = smoothstep(board_radius * 0.18, -board_radius * 0.22, depth_along_ray);
			float rim_factor = 1.0 - smoothstep(0.60, 1.05, radial);
			float keep_prob = mix(1.0, 0.30, front_factor * rim_factor);
			if (bayer4(FRAGCOORD.xy) >= keep_prob) {
				discard;
			}
		}
	}

	ALBEDO = srgb_to_linear(star_cov);
}
"""

var _cloud_shader: Shader = null
var _star_shader: Shader = null

var _frame_banks: Array[Dictionary] = []
var _floaters: Array[Dictionary] = []
var _cloud_mats: Array[Dictionary] = []
var _star_entries: Array[Dictionary] = []
var _star_mats: Array[Dictionary] = []

var _dimmed: bool = false
var _anim_accum: float = 0.0
var _time: float = 0.0
var _board_center: Vector3 = Vector3.ZERO
var _board_radius: float = 10.0
var _ref_ortho_size: float = 18.0
var _last_zoom_scale: float = -1.0
var _session_seed: int = 0
var _last_map_size: Vector2i = Vector2i(10, 10)
var _cursor_pos: Vector2 = Vector2(-9999.0, -9999.0)
var _cursor_active: bool = false

func _ensure_shaders() -> void:
	if _cloud_shader == null:
		_cloud_shader = Shader.new()
		_cloud_shader.code = BILLBOARD_CLOUD_SHADER
	if _star_shader == null:
		_star_shader = Shader.new()
		_star_shader.code = BILLBOARD_STAR_SHADER

func _cloud_tone(tone_id: int) -> Array[Vector3]:
	match tone_id:
		0: # Classic mid ink1
			return [Vector3(0.0, 0.44, 0.0), Vector3(0.0, 0.62, 0.0)]
		1: # Pale airy mist ink1
			return [Vector3(0.0, 0.28, 0.0), Vector3(0.0, 0.42, 0.0)]
		2: # Deep rich night ink1
			return [Vector3(0.0, 0.58, 0.0), Vector3(0.0, 0.76, 0.0)]
		3: # Dusk plum/indigo overprint (ink0 + ink1)
			return [Vector3(0.32, 0.38, 0.0), Vector3(0.46, 0.52, 0.0)]
		_: # Soft twilight overprint (ink0 + ink1 + touch of ink2)
			return [Vector3(0.22, 0.22, 0.12), Vector3(0.34, 0.34, 0.18)]

func reroll_seed(custom_seed: int = -1) -> void:
	build_for_map(_last_map_size, custom_seed)

func build_for_map(map_size: Vector2i, seed_override: int = -1) -> void:
	_last_map_size = map_size
	_ensure_shaders()
	for c in get_children():
		c.queue_free()
	_frame_banks.clear()
	_floaters.clear()
	_cloud_mats.clear()
	_star_entries.clear()
	_star_mats.clear()
	_last_zoom_scale = -1.0

	var spacing: float = GameConfig.TILE_SIZE + GameConfig.TILE_GAP
	var half_w: float = map_size.x * spacing * 0.5
	var half_h: float = map_size.y * spacing * 0.5
	var center := Vector3(
		(map_size.x - 1) * spacing * 0.5,
		0.0,
		(map_size.y - 1) * spacing * 0.5
	)
	var board_radius: float = maxf(Vector2(half_w, half_h).length(), 2.5)
	_board_center = center
	_board_radius = board_radius
	_ref_ortho_size = maxf(board_radius * 2.15, 5.5)

	var rng := RandomNumberGenerator.new()
	if seed_override >= 0:
		_session_seed = seed_override
	else:
		rng.randomize()
		_session_seed = rng.randi()
	rng.seed = _session_seed
	print("[Ornaments] Built for %dx%d (seed: %d)" % [map_size.x, map_size.y, _session_seed])

	# Rotate the entire 360-deg framing cradle by a 90-deg isometric step + subtle twist
	var global_rot: float = float(rng.randi_range(0, 3)) * (PI * 0.5) + rng.randf_range(-0.10, 0.10)
	var var_shift: int = rng.randi_range(0, 2)

	# -------------------------------------------------------------------------
	# 1. BOLD, AUTHORED 360° ISOMETRIC CLOUD CRADLE (8 lush multi-layered masses)
	# -------------------------------------------------------------------------
	# At 45-deg isometric yaw (camera looking from +X,+Z toward -X,-Z):
	#   1.25*PI (-X,-Z) = TOP CROWN behind the board
	#   0.25*PI (+X,+Z) = BOTTOM BASE beneath the front cliff
	#   0.88*PI & 1.62*PI = UPPER-LEFT & UPPER-RIGHT corner triangles!
	#   0.58*PI & 1.92*PI = LOWER-LEFT & LOWER-RIGHT corner triangles!
	# Pulling dist_m in (1.14..1.34) with bold scales (1.16..1.38) creates sweeping,
	# cohesive framing banks that hug the island with intentional open sky channels,
	# while the Bayer stipple veil keeps any foreground overlap 100% readable!
	var frame_specs: Array[Dictionary] = [
		# 1. Upper-Left Grand Corner Cradle (sweeps behind & left of the diamond's upper-left flank)
		{"ang": PI * 0.94, "dist_m": 1.22, "y_m":  0.24, "scale_m": 1.36, "variants": [1, 0, 2, 3], "tones": [0, 3, 1, 2]},
		# 2. Upper-Right Elevated Corner Cradle (frames the upper-right sky triangle!)
		{"ang": PI * 1.56, "dist_m": 1.26, "y_m":  0.30, "scale_m": 1.28, "variants": [2, 1, 0, 3], "tones": [0, 3, 1, 4]},
		# 3. High North-West Crown Bank (rises behind the top peak of the board so the top sky is never bald!)
		{"ang": PI * 1.25, "dist_m": 1.34, "y_m":  0.42, "scale_m": 1.22, "variants": [1, 2, 3],    "tones": [1, 3, 0]},

		# 4. Lower-Right Foreground Cradle (lush low bank hugging the front-right cliff; stipples cleanly over tiles)
		{"ang": PI * 1.96, "dist_m": 1.18, "y_m": -0.26, "scale_m": 1.32, "variants": [0, 1, 2, 3], "tones": [0, 3, 2, 1]},
		# 5. Lower-Left Counter-Cradle (frames the bottom-left triangle)
		{"ang": PI * 0.54, "dist_m": 1.24, "y_m": -0.22, "scale_m": 1.20, "variants": [2, 0, 3],    "tones": [2, 1, 4]},
		# 6. Front-South Under-Cliff Pillow (cradles the front tip of the island from below)
		{"ang": PI * 0.25, "dist_m": 1.12, "y_m": -0.44, "scale_m": 1.16, "variants": [1, 2, 3],    "tones": [1, 3, 0]},

		# 7 & 8. Deep Under-Island Abyss Beds (fill steep top-down views & panned vistas)
		{"ang": PI * 0.80, "dist_m": 0.78, "y_m": -0.78, "scale_m": 1.18, "variants": [0, 2, 3],    "tones": [3, 1, 0]},
		{"ang": PI * 1.75, "dist_m": 0.82, "y_m": -0.74, "scale_m": 1.14, "variants": [1, 0, 3],    "tones": [1, 4, 2]},
	]

	var seed_counter := rng.randf_range(1.0, 500.0)
	for b_idx in range(frame_specs.size()):
		var spec: Dictionary = frame_specs[b_idx]
		var base_ang := float(spec["ang"]) + global_rot + rng.randf_range(-0.07, 0.07)
		var dist := board_radius * float(spec["dist_m"]) * rng.randf_range(0.95, 1.05)
		var base_y := board_radius * (float(spec["y_m"]) + rng.randf_range(-0.05, 0.05))
		var sc_m := float(spec["scale_m"]) * rng.randf_range(0.92, 1.08)
		var variants: Array = spec["variants"]
		var tones: Array = spec["tones"]

		var bank_root := Node3D.new()
		bank_root.position = center + Vector3(cos(base_ang) * dist, base_y, sin(base_ang) * dist)
		add_child(bank_root)

		var tangent := Vector3(-sin(base_ang), 0.0, cos(base_ang))
		var outward := Vector3(cos(base_ang), 0.0, sin(base_ang))

		# Tight, cohesive intra-cluster overlap so sub-clouds merge into one grand
		# multi-tone illustrated formation rather than drifting apart into stray clumps!
		for l_idx in range(variants.size()):
			seed_counter += 2.13
			var raw_v: int = int(variants[l_idx])
			var v: int = 3 if raw_v == 3 else (raw_v + var_shift) % 3
			var t_id: int = int(tones[l_idx])
			if rng.randf() < 0.28:
				if t_id == 0: t_id = 2
				elif t_id == 2: t_id = 0
				elif t_id == 3: t_id = 4
				elif t_id == 4: t_id = 3
			var tone_pair := _cloud_tone(t_id)
			var aspect: float = 2.05 if v == 1 else (1.55 if v == 3 else 1.82)

			var w_mult: float
			var local_off := Vector3.ZERO
			var has_stars := 1
			match l_idx:
				0:
					w_mult = 1.05
					has_stars = 1
				1:
					# Rich overprint backing cloud rising right behind & slightly offset from the hero mass
					w_mult = 0.90
					local_off = tangent * (board_radius * 0.24 * sc_m) + outward * (board_radius * 0.22 * sc_m) + Vector3(0.0, board_radius * 0.16 * sc_m, 0.0)
					has_stars = 0
				2:
					# Overlapping shoulder cloud extending the bank gracefully along the perimeter arc
					w_mult = 0.78
					local_off = -tangent * (board_radius * 0.36 * sc_m) - outward * (board_radius * 0.10 * sc_m) + Vector3(0.0, -board_radius * 0.11 * sc_m, 0.0)
					has_stars = 1
				_:
					# Nestled flank pufflet bridging into the open sky
					w_mult = 0.52
					local_off = tangent * (board_radius * 0.54 * sc_m) - outward * (board_radius * 0.12 * sc_m) + Vector3(0.0, -board_radius * 0.14 * sc_m, 0.0)
					has_stars = 0

			var w: float = board_radius * w_mult * sc_m
			_spawn_cloud_quad(bank_root, local_off, Vector2(w, w / aspect), aspect, v, seed_counter, tone_pair[0], tone_pair[1], has_stars)

		_frame_banks.append({
			"node": bank_root,
			"center": center,
			"dist": dist,
			"base_ang": base_ang,
			"base_y": base_y,
			"sway_amp": 0.024,
			"sway_speed": 0.09 + float(b_idx) * 0.014,
			"bob_amp": board_radius * 0.014,
			"bob_speed": 0.24 + float(b_idx) * 0.03,
			"phase": float(b_idx) * 1.19,
		})

	# -------------------------------------------------------------------------
	# 2. THREE DETACHED FLOATY DRIFTERS (lazy accent wisps across canopy & abyss)
	# -------------------------------------------------------------------------
	var floater_specs: Array[Dictionary] = [
		{"z_frac": -0.26, "y_m":  0.46, "w_m": 0.44, "speed":  0.0052, "phase": 0.22, "seed": 19.4, "tone": 0},
		{"z_frac":  0.28, "y_m":  0.58, "w_m": 0.36, "speed": -0.0044, "phase": 0.68, "seed": 31.8, "tone": 1},
		{"z_frac":  0.10, "y_m": -0.52, "w_m": 0.46, "speed": -0.0048, "phase": 0.46, "seed": 59.6, "tone": 2},
	]

	for f_spec in floater_specs:
		var fw: float = board_radius * float(f_spec["w_m"]) * rng.randf_range(0.90, 1.10)
		var f_aspect := 1.60
		var fh := fw / f_aspect
		var fy := board_radius * (float(f_spec["y_m"]) + rng.randf_range(-0.05, 0.05))
		var f_seed := float(f_spec["seed"]) + rng.randf_range(0.0, 200.0)
		var f_tone := _cloud_tone(int(f_spec["tone"]))

		var cloud_holder := Node3D.new()
		add_child(cloud_holder)
		_spawn_cloud_quad(
			cloud_holder, Vector3.ZERO, Vector2(fw, fh), f_aspect, 3, f_seed,
			f_tone[0], f_tone[1], 1
		)

		_floaters.append({
			"cloud": cloud_holder,
			"center": center,
			"span": board_radius * 1.50,
			"z_off": board_radius * float(f_spec["z_frac"]),
			"base_y": fy,
			"speed": float(f_spec["speed"]) * (1.0 if rng.randf() < 0.5 else -1.0),
			"progress": rng.randf(),
			"bob_amp": board_radius * 0.012,
		})

	_update_floaters(0.0)

	# -------------------------------------------------------------------------
	# 3. ZOOM-ADAPTIVE STARFIELD (68 clusters / ~175 stars bridging the open sky)
	# -------------------------------------------------------------------------
	var star_unit: float = board_radius * 0.056
	var star_clusters := 68

	for i in range(star_clusters):
		var ang := (TAU * float(i)) / float(star_clusters) + rng.randf_range(-0.08, 0.08)
		var tier := i % 5
		var dist: float
		var y: float

		if tier == 0:
			dist = board_radius * rng.randf_range(0.45, 1.40)
			y = board_radius * rng.randf_range(-0.98, -0.46)
		elif tier == 1:
			dist = board_radius * rng.randf_range(0.50, 1.65)
			y = board_radius * rng.randf_range(0.44, 0.98)
		else:
			var t_r := sqrt(rng.randf())
			dist = board_radius * lerpf(1.12, 2.25, t_r)
			y = board_radius * rng.randf_range(-0.72, 0.78)

		var anchor := center + Vector3(cos(ang) * dist, y, sin(ang) * dist)

		var sub_count := 2 if (i % 3 != 0) else 3
		for g in range(sub_count):
			var pos := anchor
			if g > 0:
				var sp := board_radius * 0.11
				pos += Vector3(rng.randf_range(-sp, sp), rng.randf_range(-sp * 0.8, sp * 0.8), rng.randf_range(-sp, sp))

			var kind: int
			var sz: float
			if g == 0:
				var roll := rng.randf()
				if roll < 0.46:
					kind = 0
					sz = star_unit * rng.randf_range(0.72, 1.05)
				elif roll < 0.82:
					kind = 1
					sz = star_unit * rng.randf_range(0.58, 0.86)
				else:
					kind = 3
					sz = star_unit * rng.randf_range(0.78, 1.12)
			else:
				kind = 2 if (g == 1) else 1
				sz = star_unit * rng.randf_range(0.28, 0.44)

			var cov: Vector3
			if g == 0 and (i % 6 == 0):
				cov = Vector3(0.0, 0.0, rng.randf_range(0.78, 0.95))
			elif i % 5 == 0:
				cov = Vector3(0.36, 0.42, 0.0)
			else:
				var c_val := rng.randf_range(0.50, 0.74) if g == 0 else rng.randf_range(0.38, 0.56)
				cov = Vector3(0.0, c_val, 0.0)

			_spawn_star_quad(pos, sz, kind, cov, board_radius, rng)

	# -------------------------------------------------------------------------
	# 4. OUTER HORIZON CLOUDSCAPE (preserves inner cradle 100%, extends sky beyond frame)
	# -------------------------------------------------------------------------
	# Appended after the inner cradle & starfield so the existing composition is
	# untouched, while outer banks bleed across the 810x810 viewport borders at
	# default zoom and populate the surrounding sky when panning or orbiting!
	var outer_specs: Array[Dictionary] = [
		# Upper-left & upper-right frame-edge bleed banks (partially cropped by top/side borders)
		{"ang": PI * 1.04, "dist_m": 2.12, "y_m":  0.68, "scale_m": 1.34, "variants": [1, 2, 3], "tones": [1, 3, 0]},
		{"ang": PI * 1.46, "dist_m": 2.18, "y_m":  0.74, "scale_m": 1.30, "variants": [0, 1, 3], "tones": [1, 4, 0]},
		# Far left & far right lateral sky banks (enter view when panning sideways & bleed at edges)
		{"ang": PI * 0.76, "dist_m": 2.38, "y_m":  0.06, "scale_m": 1.42, "variants": [1, 0, 3], "tones": [0, 1, 3]},
		{"ang": PI * 1.76, "dist_m": 2.34, "y_m":  0.04, "scale_m": 1.38, "variants": [2, 1, 3], "tones": [1, 3, 2]},
		# Lower-left & lower-right outer abyss/border banks (cropped by bottom/side frame edges)
		{"ang": PI * 0.44, "dist_m": 2.16, "y_m": -0.72, "scale_m": 1.32, "variants": [0, 2, 3], "tones": [1, 3, 0]},
		{"ang": PI * 0.06, "dist_m": 2.22, "y_m": -0.78, "scale_m": 1.28, "variants": [1, 2],    "tones": [1, 4]},
		# Distant high crown horizon mass (keeps deep panned/tilted sky feeling endless)
		{"ang": PI * 1.25, "dist_m": 2.75, "y_m":  0.96, "scale_m": 1.46, "variants": [1, 0, 3], "tones": [1, 3, 0]},
	]

	for o_idx in range(outer_specs.size()):
		var spec: Dictionary = outer_specs[o_idx]
		var base_ang := float(spec["ang"]) + global_rot + rng.randf_range(-0.08, 0.08)
		var dist := board_radius * float(spec["dist_m"]) * rng.randf_range(0.94, 1.06)
		var base_y := board_radius * (float(spec["y_m"]) + rng.randf_range(-0.06, 0.06))
		var sc_m := float(spec["scale_m"]) * rng.randf_range(0.92, 1.08)
		var variants: Array = spec["variants"]
		var tones: Array = spec["tones"]

		var bank_root := Node3D.new()
		bank_root.position = center + Vector3(cos(base_ang) * dist, base_y, sin(base_ang) * dist)
		add_child(bank_root)

		var tangent := Vector3(-sin(base_ang), 0.0, cos(base_ang))
		var outward := Vector3(cos(base_ang), 0.0, sin(base_ang))

		for l_idx in range(variants.size()):
			seed_counter += 2.39
			var raw_v: int = int(variants[l_idx])
			var v: int = 3 if raw_v == 3 else (raw_v + var_shift) % 3
			var t_id: int = int(tones[l_idx])
			if rng.randf() < 0.28:
				if t_id == 0: t_id = 2
				elif t_id == 2: t_id = 0
				elif t_id == 3: t_id = 4
				elif t_id == 4: t_id = 3
			var tone_pair := _cloud_tone(t_id)
			var aspect: float = 2.05 if v == 1 else (1.55 if v == 3 else 1.82)

			var w_mult: float
			var local_off := Vector3.ZERO
			var has_stars := 1
			match l_idx:
				0:
					w_mult = 1.05
					has_stars = 1
				1:
					w_mult = 0.88
					local_off = tangent * (board_radius * 0.28 * sc_m) + outward * (board_radius * 0.24 * sc_m) + Vector3(0.0, board_radius * 0.16 * sc_m, 0.0)
					has_stars = 0
				_:
					w_mult = 0.62
					local_off = -tangent * (board_radius * 0.42 * sc_m) - outward * (board_radius * 0.12 * sc_m) + Vector3(0.0, -board_radius * 0.13 * sc_m, 0.0)
					has_stars = 1

			var w: float = board_radius * w_mult * sc_m
			_spawn_cloud_quad(bank_root, local_off, Vector2(w, w / aspect), aspect, v, seed_counter, tone_pair[0], tone_pair[1], has_stars)

		_frame_banks.append({
			"node": bank_root,
			"center": center,
			"dist": dist,
			"base_ang": base_ang,
			"base_y": base_y,
			"sway_amp": 0.018,
			"sway_speed": 0.07 + float(o_idx) * 0.011,
			"bob_amp": board_radius * 0.016,
			"bob_speed": 0.20 + float(o_idx) * 0.025,
			"phase": float(o_idx) * 1.41 + 0.7,
		})

	# Two distant outer-sky detached cloudlets drifting across the far perimeter
	var outer_floaters: Array[Dictionary] = [
		{"z_frac": -1.35, "y_m":  0.78, "w_m": 0.56, "speed":  0.0038, "phase": 0.34, "seed": 89.3, "tone": 1},
		{"z_frac":  1.42, "y_m": -0.82, "w_m": 0.58, "speed": -0.0035, "phase": 0.78, "seed": 103.7, "tone": 0},
	]
	for of_spec in outer_floaters:
		var ofw: float = board_radius * float(of_spec["w_m"])
		var of_aspect := 1.60
		var of_tone := _cloud_tone(int(of_spec["tone"]))
		var of_holder := Node3D.new()
		add_child(of_holder)
		_spawn_cloud_quad(
			of_holder, Vector3.ZERO, Vector2(ofw, ofw / of_aspect), of_aspect, 3, float(of_spec["seed"]),
			of_tone[0], of_tone[1], 1
		)
		_floaters.append({
			"cloud": of_holder,
			"center": center,
			"span": board_radius * 2.45,
			"z_off": board_radius * float(of_spec["z_frac"]),
			"base_y": board_radius * float(of_spec["y_m"]),
			"speed": float(of_spec["speed"]) * (1.0 if rng.randf() < 0.5 else -1.0),
			"progress": rng.randf(),
			"bob_amp": board_radius * 0.015,
		})
	_update_floaters(0.0)

	# Extend star clusters into the outer cloudscape (2.25R..3.35R) so panned sky stays starry
	var outer_star_clusters := 32
	for oi in range(outer_star_clusters):
		var oang := (TAU * float(oi)) / float(outer_star_clusters) + rng.randf_range(-0.10, 0.10)
		var odist := board_radius * rng.randf_range(2.20, 3.35)
		var oy := board_radius * rng.randf_range(-1.15, 1.15)
		var oanchor := center + Vector3(cos(oang) * odist, oy, sin(oang) * odist)
		for og in range(2):
			var opos := oanchor
			if og > 0:
				var osp := board_radius * 0.14
				opos += Vector3(rng.randf_range(-osp, osp), rng.randf_range(-osp, osp), rng.randf_range(-osp, osp))
			var okind := (0 if oi % 2 == 0 else 1) if og == 0 else 2
			var osz := star_unit * (rng.randf_range(0.68, 1.02) if og == 0 else rng.randf_range(0.28, 0.42))
			var ocov := Vector3(0.0, 0.0, 0.85) if (og == 0 and oi % 7 == 0) else Vector3(0.0, 0.56 if og == 0 else 0.40, 0.0)
			_spawn_star_quad(opos, osz, okind, ocov, board_radius, rng)

	_ensure_ortho_camera_clip_margin()
	_update_star_zoom_scale()

func _ensure_ortho_camera_clip_margin() -> void:
	# Prevent orthographic near-plane clipping on small boards (and tall cloud banks!)
	# when panning or pitching: pulling an orthographic Camera3D back along its local +Z
	# view axis does NOT alter zoom/framing at all, while giving huge near/far headroom.
	var vp := get_viewport()
	if vp == null:
		return
	var cam := vp.get_camera_3d()
	if cam == null or cam.projection != Camera3D.PROJECTION_ORTHOGONAL:
		return
	var safe_dist := maxf(_board_radius * 5.0 + 40.0, 80.0)
	if cam.position.length() > 0.001 and cam.position.x == 0.0 and cam.position.y == 0.0:
		if cam.position.z < safe_dist:
			cam.position.z = safe_dist
	cam.far = maxf(cam.far, safe_dist * 3.0)

func _spawn_cloud_quad(
	parent: Node3D,
	local_pos: Vector3,
	quad_size: Vector2,
	aspect: float,
	variant: int,
	seed_val: float,
	ink_cov: Vector3,
	band_cov: Vector3,
	has_stars: int
) -> void:
	var quad := QuadMesh.new()
	quad.size = quad_size

	var mult := 0.35 if _dimmed else 1.0
	var mat := ShaderMaterial.new()
	mat.shader = _cloud_shader
	mat.set_shader_parameter("ink_cov", ink_cov * mult)
	mat.set_shader_parameter("band_cov", band_cov * mult)
	mat.set_shader_parameter("seed", seed_val)
	mat.set_shader_parameter("aspect", aspect)
	mat.set_shader_parameter("variant", variant)
	mat.set_shader_parameter("has_stars", has_stars)
	mat.set_shader_parameter("board_center", _board_center)
	mat.set_shader_parameter("board_radius", _board_radius)

	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = local_pos
	parent.add_child(mi)

	_cloud_mats.append({"mat": mat, "ink_cov": ink_cov, "band_cov": band_cov})

func _spawn_star_quad(
	world_pos: Vector3,
	sz: float,
	kind: int,
	cov: Vector3,
	board_radius: float,
	rng: RandomNumberGenerator
) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(sz, sz)

	var mult := 0.35 if _dimmed else 1.0
	var mat := ShaderMaterial.new()
	mat.shader = _star_shader
	mat.set_shader_parameter("star_cov", cov * mult)
	mat.set_shader_parameter("star_kind", kind)
	mat.set_shader_parameter("zoom_scale", 1.0)
	mat.set_shader_parameter("board_center", _board_center)
	mat.set_shader_parameter("board_radius", _board_radius)

	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = world_pos
	add_child(mi)

	_star_mats.append({"mat": mat, "cov": cov})
	_star_entries.append({
		"node": mi,
		"base_y": world_pos.y,
		"bob_amp": board_radius * rng.randf_range(0.004, 0.010),
		"bob_speed": rng.randf_range(0.35, 0.80),
		"phase": rng.randf_range(0.0, TAU),
	})

func _update_star_zoom_scale() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var cam := vp.get_camera_3d()
	if cam == null or cam.projection != Camera3D.PROJECTION_ORTHOGONAL:
		return
	var ratio := clampf(cam.size / maxf(_ref_ortho_size, 0.001), 0.12, 2.4)
	var z_scale := pow(ratio, 0.72)
	if absf(z_scale - _last_zoom_scale) < 0.015:
		return
	_last_zoom_scale = z_scale
	for sm in _star_mats:
		var mat: ShaderMaterial = sm["mat"]
		mat.set_shader_parameter("zoom_scale", z_scale)

func set_dimmed(dimmed: bool) -> void:
	if _dimmed == dimmed:
		return
	_dimmed = dimmed
	var mult := 0.35 if _dimmed else 1.0
	for cm in _cloud_mats:
		var mat: ShaderMaterial = cm["mat"]
		mat.set_shader_parameter("ink_cov", (cm["ink_cov"] as Vector3) * mult)
		mat.set_shader_parameter("band_cov", (cm["band_cov"] as Vector3) * mult)
	for sm in _star_mats:
		var mat: ShaderMaterial = sm["mat"]
		mat.set_shader_parameter("star_cov", (sm["cov"] as Vector3) * mult)

func set_cursor_pos(vp_pos: Vector2) -> void:
	_cursor_pos = vp_pos
	_cursor_active = Rect2(Vector2.ZERO, Vector2(810.0, 810.0)).has_point(vp_pos)

func _compute_cursor_push_3d(base_world_pos: Vector3, cur_push: Vector3, dt: float, radius_px: float = 175.0, max_push_px: float = 26.0) -> Vector3:
	var target_push := Vector3.ZERO
	if _cursor_active:
		var vp := get_viewport()
		var cam := vp.get_camera_3d() if vp else null
		if cam and not cam.is_position_behind(base_world_pos):
			var scr := cam.unproject_position(base_world_pos)
			var diff := scr - _cursor_pos
			var dist := diff.length()
			if dist > 0.001 and dist < radius_px:
				var t := 1.0 - (dist / radius_px)
				var push_px := (diff / dist) * (t * t * max_push_px)
				var vp_h := maxf(float(vp.size.y), 1.0)
				var world_per_px := (cam.size / vp_h) if cam.projection == Camera3D.PROJECTION_ORTHOGONAL else 0.02
				var cam_right := cam.global_basis.x
				var cam_up := cam.global_basis.y
				target_push = (cam_right * push_px.x - cam_up * push_px.y) * world_per_px
	return cur_push.lerp(target_push, clampf(dt * 8.0, 0.0, 1.0))

func _update_floaters(dt: float) -> void:
	for f in _floaters:
		f["progress"] = fposmod(float(f["progress"]) + float(f["speed"]) * dt, 1.0)
		var p: float = float(f["progress"])
		var span: float = float(f["span"])
		var ctr: Vector3 = f["center"]
		var z_off: float = float(f["z_off"])

		var axis_a := Vector3(1.0, 0.0, -0.35).normalized()
		var axis_b := Vector3(0.35, 0.0, 1.0).normalized()
		var travel := lerpf(-span, span, p)
		var y := float(f["base_y"]) + sin(_time * 0.40 + p * TAU) * float(f["bob_amp"])
		var c_node: Node3D = f["cloud"]
		var base_pos := ctr + axis_a * travel + axis_b * z_off + Vector3(0.0, y, 0.0)
		var push: Vector3 = _compute_cursor_push_3d(base_pos, f.get("push", Vector3.ZERO), dt, 150.0, 22.0)
		f["push"] = push
		c_node.position = base_pos + push

func _process(delta: float) -> void:
	if not visible or _frame_banks.is_empty():
		return
	_anim_accum += delta
	var step := 1.0 / ANIM_FPS
	if _anim_accum < step:
		return
	_anim_accum = fmod(_anim_accum, step)
	_time += step

	_ensure_ortho_camera_clip_margin()
	_update_star_zoom_scale()

	for b in _frame_banks:
		var ph: float = float(b["phase"])
		var ang: float = float(b["base_ang"]) + sin(_time * float(b["sway_speed"]) + ph) * float(b["sway_amp"])
		var dist: float = float(b["dist"])
		var ctr: Vector3 = b["center"]
		var y: float = float(b["base_y"]) + sin(_time * float(b["bob_speed"]) + ph) * float(b["bob_amp"])
		var n: Node3D = b["node"]
		var base_pos := ctr + Vector3(cos(ang) * dist, y, sin(ang) * dist)
		var push: Vector3 = _compute_cursor_push_3d(base_pos, b.get("push", Vector3.ZERO), step, 185.0, 26.0)
		b["push"] = push
		n.position = base_pos + push

	_update_floaters(step)

	for s in _star_entries:
		var n: MeshInstance3D = s["node"]
		n.position.y = float(s["base_y"]) + sin(_time * float(s["bob_speed"]) + float(s["phase"])) * float(s["bob_amp"])
