shader_type canvas_item;
render_mode unshaded;

// 0 = final neutral 2-ink print (multiplicative overprint)
// 1 = ink0 coverage (greyscale)
// 2 = ink1 coverage (greyscale)
// 3 = no-ink / occupancy mask
uniform int debug_view = 0;

uniform vec3 paper : source_color = vec3(0.93, 0.91, 0.88);
uniform vec3 ink0_color : source_color = vec3(1.0, 0.282, 0.690);   // Fluorescent Pink (#ff48b0)
uniform vec3 ink1_color : source_color = vec3(0.0, 0.471, 0.749);   // Blue (#0078bf)
uniform float ink0_opacity : hint_range(0.0, 1.0) = 0.88;
uniform float ink1_opacity : hint_range(0.0, 1.0) = 0.87;

vec3 lay_ink(vec3 sheet, vec3 ink, float cov, float opacity) {
	vec3 transmittance = mix(vec3(1.0), ink, clamp(opacity, 0.0, 1.0));
	return sheet * mix(vec3(1.0), transmittance, clamp(cov, 0.0, 1.0));
}

void fragment() {
	vec4 buf = texture(TEXTURE, UV);
	float occ = buf.a;
	float cov0 = buf.r;
	float cov1 = buf.g;

	if (debug_view == 1) {
		COLOR = vec4(vec3(cov0), 1.0);
	} else if (debug_view == 2) {
		COLOR = vec4(vec3(cov1), 1.0);
	} else if (debug_view == 3) {
		// dark grey = bare paper, cyan = opaque no-ink, white = inked
		if (occ <= 0.01) {
			COLOR = vec4(0.15, 0.15, 0.15, 1.0);
		} else if (cov0 <= 0.001 && cov1 <= 0.001) {
			COLOR = vec4(0.0, 0.85, 0.9, 1.0);
		} else {
			COLOR = vec4(1.0, 1.0, 1.0, 1.0);
		}
	} else {
		vec3 sheet = paper;
		sheet = lay_ink(sheet, ink0_color, cov0, ink0_opacity);
		sheet = lay_ink(sheet, ink1_color, cov1, ink1_opacity);
		COLOR = vec4(clamp(sheet, vec3(0.0), vec3(1.0)), 1.0);
	}
}
