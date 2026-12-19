shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, ambient_light_disabled,
	specular_disabled, fog_disabled, depth_draw_opaque;

uniform float ink0_coverage : hint_range(0.0, 1.0) = 1.0;
uniform float ink1_coverage : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	ALBEDO = vec3(ink0_coverage, ink1_coverage, 0.0);
	ALPHA = 1.0;
}
