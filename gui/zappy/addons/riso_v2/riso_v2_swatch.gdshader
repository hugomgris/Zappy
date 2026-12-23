shader_type canvas_item;
render_mode unshaded;

uniform vec3 swatch_color : source_color = vec3(1.0, 0.28, 0.69);
uniform vec3 sheet_paper : source_color = vec3(0.93, 0.91, 0.88);
uniform vec3 border_ink : source_color = vec3(0.12, 0.10, 0.18);
uniform bool is_paper_swatch = false;
uniform bool is_selected = false;
uniform vec2 button_size_px = vec2(26.0, 26.0);

uniform float pitch_px = 3.0;
uniform float angle_deg = 22.5;
uniform float ink_coverage : hint_range(0.5, 1.0) = 0.86;
uniform float ink_opacity : hint_range(0.5, 1.0) = 0.92;
uniform float paper_grain_amount = 0.085;
uniform float ink_unevenness = 0.18;
uniform float boil_strength : hint_range(0.0, 1.0) = 0.0;
uniform float boil_fps = 4.0;
uniform float seed_offset = 0.0;

float riso_hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = riso_hash(i);
	float b = riso_hash(i + vec2(1.0, 0.0));
	float c = riso_hash(i + vec2(0.0, 1.0));
	float d = riso_hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

mat2 riso_rot(float a) {
	float s = sin(a);
	float c = cos(a);
	return mat2(vec2(c, s), vec2(-s, c));
}

float halftone_hit(vec2 px, float cov, float ang, float pitch, float seed) {
	if (cov >= 0.999) {
		return 1.0;
	}
	vec2 sp = riso_rot(radians(ang)) * px / max(pitch, 1.0);
	vec2 cell = floor(sp);
	vec2 local = fract(sp) - 0.5;

	vec2 j = vec2(
		riso_hash(cell + vec2(seed, 1.7)) - 0.5,
		riso_hash(cell + vec2(7.3, seed)) - 0.5
	) * 0.18;

	float squish = 1.0 + (riso_hash(cell + vec2(3.1, 17.9)) - 0.5) * 0.60;
	float rot = riso_hash(cell + vec2(11.3, 5.7)) * 6.28318;
	vec2 q = riso_rot(rot) * (local - j);
	q.x *= squish;

	float radius = sqrt(clamp(cov, 0.0, 1.0)) * 0.72;
	float aa = 0.65 / max(pitch, 1.0) + 0.004;
	return 1.0 - smoothstep(radius - aa, radius + aa, length(q));
}

vec3 lay_ink(vec3 sheet, vec3 ink, float hit, float opacity) {
	vec3 transmittance = mix(vec3(1.0), ink, clamp(opacity, 0.0, 1.0));
	return sheet * mix(vec3(1.0), transmittance, clamp(hit, 0.0, 1.0));
}

void fragment() {
	vec2 px = UV * button_size_px;
	vec2 screen_px = FRAGCOORD.xy;

	float boil_step = boil_strength > 0.001 ? floor(TIME * boil_fps) : 0.0;
	vec2 boil_reg = boil_strength > 0.001 ? (vec2(
		riso_hash(vec2(boil_step + seed_offset, 3.1)) - 0.5,
		riso_hash(vec2(boil_step + seed_offset, 9.7)) - 0.5
	) * 1.3 * boil_strength) : vec2(0.0);

	vec2 jmp_g = boil_strength > 0.001 ? vec2(
		riso_hash(vec2(boil_step, 1.3)),
		riso_hash(vec2(boil_step, 7.9))
	) * 97.0 : vec2(0.0);
	vec2 jmp_f = boil_strength > 0.001 ? vec2(
		riso_hash(vec2(boil_step + seed_offset, 31.3)),
		riso_hash(vec2(boil_step + seed_offset, 41.9))
	) * 97.0 : vec2(0.0);

	// Base paper fiber grain
	float grain = value_noise(screen_px / 2.0 + jmp_g) - 0.5;
	float tooth = grain * 0.35;

	vec3 col;
	if (is_paper_swatch) {
		// Paper stock sample: stronger tactile fiber tooth + subtle warm/cool mottle
		float paper_mottle = (value_noise(screen_px / 14.0 + vec2(seed_offset) + jmp_f) - 0.5) * 0.05;
		col = swatch_color + vec3(grain * paper_grain_amount * 1.45 + paper_mottle);
	} else {
		// Ink printed onto current active paper stock with Riso registration & halftone edge
		vec3 sheet = sheet_paper + vec3(grain * paper_grain_amount);

		// Slight misregistered ink pad inside the swatch so paper peeks at one edge like a real Riso test chip
		vec2 ink_uv = (px + vec2(-0.9, 0.8) + boil_reg) / button_size_px;
		float pad_inset = is_selected ? 0.13 : 0.06;
		bool inside_pad = ink_uv.x >= pad_inset && ink_uv.x <= (1.0 - pad_inset) &&
		                  ink_uv.y >= pad_inset && ink_uv.y <= (1.0 - pad_inset);

		// Subtle radial ink falloff near edges so halftone dots open up slightly at the perimeter
		vec2 centered = abs(ink_uv - vec2(0.5)) * 2.0;
		float edge_wear = smoothstep(0.55, 1.0, max(centered.x, centered.y));
		float local_cov = clamp(ink_coverage - edge_wear * 0.16, 0.0, 1.0);

		float hit = inside_pad ? halftone_hit(screen_px + boil_reg, local_cov, angle_deg, pitch_px, 5.0 + seed_offset + boil_step * 0.37) : 0.0;
		float broad = value_noise(screen_px / 120.0 + vec2(seed_offset, 4.2)) - 0.5;
		float fine  = value_noise(screen_px / 4.5 + vec2(11.4, seed_offset) + jmp_f) - 0.5;
		float uneven = (broad * 0.30 + fine * 0.70 - tooth) * 2.0 * ink_unevenness;

		col = lay_ink(sheet, swatch_color, hit, clamp(ink_opacity + uneven, 0.0, 1.0));
	}

	// Stamp-printed border (selected gets crisp double paper-knockout + dark outer frame)
	float bw = is_selected ? 2.5 : 1.25;
	bool on_outer_border = px.x < bw || px.x > (button_size_px.x - bw) ||
	                       px.y < bw || px.y > (button_size_px.y - bw);
	if (on_outer_border) {
		float b_mottle = (value_noise(screen_px / 3.5 + jmp_f) - 0.5) * 0.12;
		vec3 b_col = is_selected ? (sheet_paper + vec3(grain * paper_grain_amount)) : (border_ink + vec3(b_mottle));
		col = b_col;
	}

	COLOR = vec4(clamp(col, vec3(0.0), vec3(1.0)), 1.0);
}
