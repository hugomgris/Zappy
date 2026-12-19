shader_type canvas_item;
render_mode unshaded;

uniform float ink0_coverage : hint_range(0.0, 1.0) = 1.0;
uniform float ink1_coverage : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	COLOR = vec4(ink0_coverage, ink1_coverage, 0.0, COLOR.a);
}
