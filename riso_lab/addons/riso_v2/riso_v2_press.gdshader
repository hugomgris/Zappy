shader_type canvas_item;
render_mode unshaded;

// 0 = final 2-ink press print
// 1 = ink0 coverage (greyscale, at ink0 registration)
// 2 = ink1 coverage (greyscale, at ink1 registration)
// 3 = no-ink / occupancy mask (unshifted)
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

// Screen character
uniform float dot_softness : hint_range(0.0, 2.0) = 0.65;
uniform float dot_jitter : hint_range(0.0, 1.0) = 0.18;
uniform float dot_shape_variation : hint_range(0.0, 1.0) = 0.30;

float riso_hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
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

	vec4 buf0 = sample_buffer(TEXTURE, UV + ink0_reg_px * texel);
	vec4 buf1 = sample_buffer(TEXTURE, UV + ink1_reg_px * texel);

	float cov0 = buf0.r;
	float cov1 = buf1.g;

	if (debug_view == 1) {
		COLOR = vec4(vec3(cov0), 1.0);
	} else if (debug_view == 2) {
		COLOR = vec4(vec3(cov1), 1.0);
	} else if (debug_view == 3) {
		vec4 base = sample_buffer(TEXTURE, UV);
		if (base.a <= 0.01) {
			COLOR = vec4(0.15, 0.15, 0.15, 1.0);
		} else if (base.r <= 0.001 && base.g <= 0.001) {
			COLOR = vec4(0.0, 0.85, 0.9, 1.0);
		} else {
			COLOR = vec4(1.0, 1.0, 1.0, 1.0);
		}
	} else {
		float hit0 = halftone_hit(px + ink0_reg_px, cov0, ink0_angle_deg, ink0_pitch_px, 1.0);
		float hit1 = halftone_hit(px + ink1_reg_px, cov1, ink1_angle_deg, ink1_pitch_px, 14.0);

		vec3 sheet = paper;
		sheet = lay_ink(sheet, ink0_color, hit0, ink0_opacity);
		sheet = lay_ink(sheet, ink1_color, hit1, ink1_opacity);
		COLOR = vec4(clamp(sheet, vec3(0.0), vec3(1.0)), 1.0);
	}
}
