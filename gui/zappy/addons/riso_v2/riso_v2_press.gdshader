shader_type canvas_item;
render_mode unshaded;

// 0 = final 3-ink press print
// 1 = ink0 coverage (greyscale, at ink0 registration)
// 2 = ink1 coverage (greyscale, at ink1 registration)
// 3 = ink2 coverage (greyscale, at ink2 registration)
// 4 = no-ink / occupancy mask (unshifted)
uniform int debug_view = 0;

// Paper & Inks
uniform vec3 paper : source_color = vec3(0.93, 0.91, 0.88);

uniform vec3 ink0_color : source_color = vec3(1.0, 0.282, 0.690); // Fluorescent Pink
uniform float ink0_opacity : hint_range(0.0, 1.0) = 0.88;
uniform float ink0_angle_deg = 15.0;
uniform float ink0_pitch_px = 5.0;
uniform vec2 ink0_reg_px = vec2(0.0, 0.0);

uniform vec3 ink1_color : source_color = vec3(0.0, 0.471, 0.749); // Blue
uniform float ink1_opacity : hint_range(0.0, 1.0) = 0.87;
uniform float ink1_angle_deg = 45.0;
uniform float ink1_pitch_px = 5.0;
uniform vec2 ink1_reg_px = vec2(-1.5, 1.2);

uniform vec3 ink2_color : source_color = vec3(1.0, 0.78, 0.0); // Sunflower Yellow
uniform float ink2_opacity : hint_range(0.0, 1.0) = 0.90;
uniform float ink2_angle_deg = 75.0;
uniform float ink2_pitch_px = 5.0;
uniform vec2 ink2_reg_px = vec2(1.2, -1.0);

// Screen character
uniform float dot_softness : hint_range(0.0, 2.0) = 0.65;
uniform float dot_jitter : hint_range(0.0, 1.0) = 0.18;
uniform float dot_shape_variation : hint_range(0.0, 1.0) = 0.30;

// Tactile print character (R6)
uniform float paper_grain_amount : hint_range(0.0, 0.15) = 0.075;
uniform float paper_grain_scale_px : hint_range(1.0, 8.0) = 2.0;
uniform float ink_unevenness : hint_range(0.0, 0.35) = 0.16;
uniform float ink_unevenness_scale_px : hint_range(32.0, 512.0) = 180.0;
uniform float ink_mottle_scale_px : hint_range(2.0, 64.0) = 5.0;

// Quantized press boil (0.0 = static; maps cleanly to ColorManager shimmer)
uniform float boil_strength : hint_range(0.0, 1.0) = 0.0;
uniform float boil_fps : hint_range(1.0, 12.0) = 4.0;
uniform float misreg_scale : hint_range(0.0, 4.0) = 1.0;

// Optional 2D UI frame / hovered-cell pitch overrides (0.0 = use ink*_pitch_px everywhere)
uniform float ui_frame_pitch_px : hint_range(0.0, 12.0) = 0.0;
uniform vec4 ui_frame_inner_rect_px = vec4(135.0, 135.0, 810.0, 810.0);
uniform float ui_hover_pitch_px : hint_range(0.0, 12.0) = 3.2;
uniform vec4 ui_hover_rect_px = vec4(0.0, 0.0, 0.0, 0.0);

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

// Border-safe sample: outside [0, 1] UV returns no ink (prevents edge wrapping)
vec4 sample_buffer(sampler2D tex, vec2 uv) {
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		return vec4(0.0);
	}
	return texture(tex, uv);
}

float halftone_hit(vec2 px, float cov, float angle_deg, float pitch, float seed) {
	if (cov <= 0.001) {
		return 0.0;
	}
	if (cov >= 0.999) {
		return 1.0;
	}

	vec2 sp = riso_rot(radians(angle_deg)) * px / max(pitch, 1.0);
	vec2 cell = floor(sp);
	vec2 local = fract(sp) - 0.5;

	vec2 j = vec2(
		riso_hash(cell + vec2(seed, 1.7)) - 0.5,
		riso_hash(cell + vec2(7.3, seed)) - 0.5
	) * dot_jitter;

	float squish = 1.0 + (riso_hash(cell + vec2(3.1, 17.9)) - 0.5) * 2.0 * dot_shape_variation;
	float rot = riso_hash(cell + vec2(11.3, 5.7)) * 6.28318;
	vec2 q = riso_rot(rot) * (local - j);
	q.x *= squish;

	float radius = sqrt(clamp(cov, 0.0, 1.0)) * 0.72;
	float aa = dot_softness / max(pitch, 1.0) + 0.004;
	return 1.0 - smoothstep(radius - aa, radius + aa, length(q));
}

vec3 lay_ink(vec3 sheet, vec3 ink, float hit, float opacity) {
	vec3 transmittance = mix(vec3(1.0), ink, clamp(opacity, 0.0, 1.0));
	return sheet * mix(vec3(1.0), transmittance, clamp(hit, 0.0, 1.0));
}

void fragment() {
	vec2 texel = TEXTURE_PIXEL_SIZE;
	vec2 px = UV / texel;

	// Quantized frame step for optional zine boil
	// Keep ink0 anchored as the sharp key plate and dampen registration jitter on UI text
	bool in_hover = ui_hover_rect_px.z > 0.5 &&
		px.x >= ui_hover_rect_px.x && px.x <= (ui_hover_rect_px.x + ui_hover_rect_px.z) &&
		px.y >= ui_hover_rect_px.y && px.y <= (ui_hover_rect_px.y + ui_hover_rect_px.w);
	bool in_board = px.x >= ui_frame_inner_rect_px.x && px.x <= (ui_frame_inner_rect_px.x + ui_frame_inner_rect_px.z) &&
		px.y >= ui_frame_inner_rect_px.y && px.y <= (ui_frame_inner_rect_px.y + ui_frame_inner_rect_px.w);
	float reg_boil_amp = (in_board && !in_hover ? 0.55 : 0.18) * boil_strength;

	float boil_step = boil_strength > 0.001 ? floor(TIME * boil_fps) : 0.0;
	vec2 boil_reg0 = vec2(0.0);
	vec2 boil_reg1 = boil_strength > 0.001 ? (vec2(
		riso_hash(vec2(boil_step, 17.3)) - 0.5,
		riso_hash(vec2(boil_step, 29.1)) - 0.5
	) * reg_boil_amp) : vec2(0.0);
	vec2 boil_reg2 = boil_strength > 0.001 ? (vec2(
		riso_hash(vec2(boil_step, 43.7)) - 0.5,
		riso_hash(vec2(boil_step, 59.3)) - 0.5
	) * reg_boil_amp) : vec2(0.0);

	vec2 reg0 = ink0_reg_px * misreg_scale + boil_reg0;
	vec2 reg1 = ink1_reg_px * misreg_scale + boil_reg1;
	vec2 reg2 = ink2_reg_px * misreg_scale + boil_reg2;

	vec4 buf0 = sample_buffer(TEXTURE, UV + reg0 * texel);
	vec4 buf1 = sample_buffer(TEXTURE, UV + reg1 * texel);
	vec4 buf2 = sample_buffer(TEXTURE, UV + reg2 * texel);

	float cov0 = buf0.r;
	float cov1 = buf1.g;
	float cov2 = buf2.b;

	if (debug_view == 1) {
		COLOR = vec4(vec3(cov0), 1.0);
	} else if (debug_view == 2) {
		COLOR = vec4(vec3(cov1), 1.0);
	} else if (debug_view == 3) {
		COLOR = vec4(vec3(cov2), 1.0);
	} else if (debug_view == 4) {
		vec4 base = sample_buffer(TEXTURE, UV);
		if (base.a <= 0.01) {
			COLOR = vec4(0.15, 0.15, 0.15, 1.0);
		} else if (base.r <= 0.001 && base.g <= 0.001 && base.b <= 0.001) {
			COLOR = vec4(0.0, 0.85, 0.9, 1.0);
		} else {
			COLOR = vec4(1.0, 1.0, 1.0, 1.0);
		}
	} else {
		float pitch0 = ink0_pitch_px;
		float pitch1 = ink1_pitch_px;
		float pitch2 = ink2_pitch_px;
		if (in_hover && ui_hover_pitch_px > 0.5) {
			pitch0 = ui_hover_pitch_px;
			pitch1 = ui_hover_pitch_px;
			pitch2 = ui_hover_pitch_px;
		} else if (!in_board && ui_frame_pitch_px > 0.5) {
			pitch0 = ui_frame_pitch_px;
			pitch1 = ui_frame_pitch_px;
			pitch2 = ui_frame_pitch_px;
		}

		float hit0 = halftone_hit(px + reg0, cov0, ink0_angle_deg, pitch0, 1.0 + boil_step * 0.37);
		float hit1 = halftone_hit(px + reg1, cov1, ink1_angle_deg, pitch1, 14.0 + boil_step * 0.53);
		float hit2 = halftone_hit(px + reg2, cov2, ink2_angle_deg, pitch2, 29.0 + boil_step * 0.71);

		// Random uncorrelated 2D jumps per boil step (no directional scrolling)
		vec2 jmp_g  = vec2(0.0); // Keep paper fiber steady so text and edges stay in focus
		vec2 jmp_b0 = boil_strength > 0.001 ? vec2(riso_hash(vec2(boil_step, 13.7)),  riso_hash(vec2(boil_step, 23.1)))  * 97.0 : vec2(0.0);
		vec2 jmp_f0 = boil_strength > 0.001 ? vec2(riso_hash(vec2(boil_step, 31.3)),  riso_hash(vec2(boil_step, 41.9)))  * 97.0 : vec2(0.0);
		vec2 jmp_b1 = boil_strength > 0.001 ? vec2(riso_hash(vec2(boil_step, 53.1)),  riso_hash(vec2(boil_step, 61.7)))  * 97.0 : vec2(0.0);
		vec2 jmp_f1 = boil_strength > 0.001 ? vec2(riso_hash(vec2(boil_step, 71.3)),  riso_hash(vec2(boil_step, 83.9)))  * 97.0 : vec2(0.0);
		vec2 jmp_b2 = boil_strength > 0.001 ? vec2(riso_hash(vec2(boil_step, 97.1)),  riso_hash(vec2(boil_step, 103.3))) * 97.0 : vec2(0.0);
		vec2 jmp_f2 = boil_strength > 0.001 ? vec2(riso_hash(vec2(boil_step, 113.7)), riso_hash(vec2(boil_step, 127.9))) * 97.0 : vec2(0.0);

		// Subtle uncoated paper fiber grain
		float grain = value_noise(px / max(paper_grain_scale_px, 1.0) + jmp_g) - 0.5;
		vec3 sheet = paper + vec3(grain * paper_grain_amount);

		// Dry/matte ink absorption: 30% broad roller drift + 70% fine porous mottle + paper tooth coupling
		float broad0 = value_noise(px / max(ink_unevenness_scale_px, 1.0) + vec2(4.2, 8.1)  + jmp_b0) - 0.5;
		float fine0  = value_noise(px / max(ink_mottle_scale_px, 1.0)     + vec2(11.4, 3.7) + jmp_f0) - 0.5;
		float broad1 = value_noise(px / max(ink_unevenness_scale_px, 1.0) + vec2(19.8, 6.3) + jmp_b1) - 0.5;
		float fine1  = value_noise(px / max(ink_mottle_scale_px, 1.0)     + vec2(27.6, 2.9) + jmp_f1) - 0.5;
		float broad2 = value_noise(px / max(ink_unevenness_scale_px, 1.0) + vec2(35.1, 4.9) + jmp_b2) - 0.5;
		float fine2  = value_noise(px / max(ink_mottle_scale_px, 1.0)     + vec2(43.2, 9.1) + jmp_f2) - 0.5;

		float tooth = grain * 0.35;
		float uneven0 = (broad0 * 0.30 + fine0 * 0.70 - tooth) * 2.0 * ink_unevenness;
		float uneven1 = (broad1 * 0.30 + fine1 * 0.70 - tooth) * 2.0 * ink_unevenness;
		float uneven2 = (broad2 * 0.30 + fine2 * 0.70 - tooth) * 2.0 * ink_unevenness;

		sheet = lay_ink(sheet, ink0_color, hit0, clamp(ink0_opacity + uneven0, 0.0, 1.0));
		sheet = lay_ink(sheet, ink1_color, hit1, clamp(ink1_opacity + uneven1, 0.0, 1.0));
		sheet = lay_ink(sheet, ink2_color, hit2, clamp(ink2_opacity + uneven2, 0.0, 1.0));
		COLOR = vec4(clamp(sheet, vec3(0.0), vec3(1.0)), 1.0);
	}
}
