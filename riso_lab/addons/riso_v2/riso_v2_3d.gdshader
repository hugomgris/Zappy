shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, ambient_light_disabled,
	specular_disabled, fog_disabled, depth_draw_opaque;

uniform float ink0_coverage : hint_range(0.0, 1.0) = 1.0;
uniform float ink1_coverage : hint_range(0.0, 1.0) = 0.0;
uniform float ink2_coverage : hint_range(0.0, 1.0) = 0.0;
// Optional: multiply uniform coverage by mesh vertex colors (R = ink0, G = ink1, B = ink2).
uniform bool use_vertex_color = false;

// Invert the SDR SubViewport's linear->sRGB output transform so exact
// coverage values [0..1] arrive intact at the press shader.
vec3 srgb_to_linear(vec3 c) {
	return mix(
		pow((c + vec3(0.055)) / 1.055, vec3(2.4)),
		c / 12.92,
		lessThan(c, vec3(0.04045))
	);
}

void fragment() {
	vec3 cov = vec3(ink0_coverage, ink1_coverage, ink2_coverage);
	if (use_vertex_color) {
		cov *= COLOR.rgb;
	}
	ALBEDO = srgb_to_linear(clamp(cov, vec3(0.0), vec3(1.0)));
}
