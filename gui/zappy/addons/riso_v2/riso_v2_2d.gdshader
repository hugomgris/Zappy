shader_type canvas_item;
render_mode unshaded;

uniform float ink0_coverage : hint_range(0.0, 1.0) = 1.0;
uniform float ink1_coverage : hint_range(0.0, 1.0) = 0.0;
uniform float ink2_coverage : hint_range(0.0, 1.0) = 0.0;
// 0 = Uniform (fonts, ColorRects, solid UI, white-on-alpha knockouts)
// 1 = Brightness (white = full ink, dark = lighter halftone / black = bare paper)
// 2 = Darkness (black/dark = full ink, white = bare paper knockout)
// 3 = DirectRGB (texture R -> ink0, G -> ink1, B -> ink2, scaled by coverage uniforms)
uniform int coverage_mode : hint_enum("Uniform,Brightness,Darkness,DirectRGB") = 0;

void fragment() {
	vec4 src = COLOR;
	if (coverage_mode == 3) {
		COLOR = vec4(src.r * ink0_coverage, src.g * ink1_coverage, src.b * ink2_coverage, src.a);
	} else {
		float weight = 1.0;
		if (coverage_mode == 1) {
			weight = max(src.r, max(src.g, src.b));
		} else if (coverage_mode == 2) {
			float luma = dot(src.rgb, vec3(0.299, 0.587, 0.114));
			weight = clamp(1.0 - luma, 0.0, 1.0);
		}
		COLOR = vec4(ink0_coverage * weight, ink1_coverage * weight, ink2_coverage * weight, src.a);
	}
}
