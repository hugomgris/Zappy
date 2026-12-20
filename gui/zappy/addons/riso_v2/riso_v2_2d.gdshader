shader_type canvas_item;
render_mode unshaded;

uniform float ink0_coverage : hint_range(0.0, 1.0) = 1.0;
uniform float ink1_coverage : hint_range(0.0, 1.0) = 0.0;
// False: uniform coverage inside alpha (fonts, solid UI icons).
// True:  multiplies coverage by darkness (1 - luminance) so white details print as bare paper.
uniform bool use_darkness_as_coverage = false;

void fragment() {
	vec4 src = COLOR;
	float weight = 1.0;
	if (use_darkness_as_coverage) {
		float luma = dot(src.rgb, vec3(0.299, 0.587, 0.114));
		weight = clamp(1.0 - luma, 0.0, 1.0);
	}
	COLOR = vec4(ink0_coverage * weight, ink1_coverage * weight, 0.0, src.a);
}
