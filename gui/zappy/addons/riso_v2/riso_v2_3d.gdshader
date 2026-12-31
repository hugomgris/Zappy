shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, ambient_light_disabled,
	specular_disabled, fog_disabled, depth_draw_opaque;

uniform float ink0_coverage : hint_range(0.0, 1.0) = 1.0;
uniform float ink1_coverage : hint_range(0.0, 1.0) = 0.0;
uniform float ink2_coverage : hint_range(0.0, 1.0) = 0.0;
// Optional: multiply uniform coverage by mesh vertex colors (R = ink0, G = ink1, B = ink2).
uniform bool use_vertex_color = false;

// Optional Risograph facet/directional shading (0.0 = flat, preserves unshaded materials)
uniform float shading_strength : hint_range(0.0, 1.0) = 0.0;
// True: locks light azimuth to screen top-left across all camera rotations.
// False: fixed world-space sun.
uniform bool camera_relative_light = true;
uniform vec3 light_dir = vec3(-0.48, 0.88, 0.0);
// How strongly active ink channels darken toward 1.0 on shadow facets
uniform float shadow_density_boost : hint_range(0.0, 1.0) = 0.65;
// How much coverage lifts on the brightest lit facets (gives solid 1.0 meshes readable planes)
uniform float highlight_lift : hint_range(0.0, 0.5) = 0.0;
// Extra ink coverage overprinted onto shadow facets (R = ink0, G = ink1, B = ink2)
uniform vec3 shadow_overprint = vec3(0.0, 0.0, 0.0);
// 0 = smooth shading; 2..8 = posterized screen-print tone bands
uniform int shade_steps : hint_range(0, 8) = 0;

// Invert the SDR SubViewport's linear->sRGB output transform so exact
// coverage values [0..1] arrive intact at the press shader.
vec3 srgb_to_linear(vec3 c) {
	if (OUTPUT_IS_SRGB) {
		return c;
	}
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

	float max_cov = max(cov.r, max(cov.g, cov.b));
	if (shading_strength > 0.001 && max_cov > 0.001) {
		vec3 world_normal = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		vec3 eff_light = normalize(light_dir);
		if (camera_relative_light) {
			vec3 cam_right = vec3(INV_VIEW_MATRIX[0].x, 0.0, INV_VIEW_MATRIX[0].z);
			vec3 cam_back  = vec3(INV_VIEW_MATRIX[2].x, 0.0, INV_VIEW_MATRIX[2].z);
			cam_right = length(cam_right) > 0.001 ? normalize(cam_right) : vec3(1.0, 0.0, 0.0);
			cam_back  = length(cam_back)  > 0.001 ? normalize(cam_back)  : vec3(0.0, 0.0, 1.0);
			eff_light = normalize(
				cam_right * light_dir.x +
				vec3(0.0, 1.0, 0.0) * light_dir.y +
				cam_back * light_dir.z
			);
		}

		float ndotl = dot(world_normal, eff_light);
		// Top face (+0.88) -> 0.0; left wall (+0.34) -> ~0.41; right wall (-0.34) -> 1.0
		float raw_shade = clamp((0.82 - ndotl) / 1.16, 0.0, 1.0);
		float shade = raw_shade;
		if (shade_steps > 0) {
			shade = floor(shade * float(shade_steps) + 0.5) / float(shade_steps);
		}
		shade *= shading_strength;

		// Gently open halftones on brightest facets so solid 1.0 objects show 3D planes
		float lit = (1.0 - raw_shade) * shading_strength;
		cov *= (1.0 - lit * highlight_lift);

		// Darken active ink channels on shadow facets + optional shadow overprint
		vec3 active = step(vec3(0.001), cov);
		cov = mix(cov, vec3(1.0), active * shade * shadow_density_boost);
		cov += shadow_overprint * shade;
	}

	ALBEDO = srgb_to_linear(clamp(cov, vec3(0.0), vec3(1.0)));
}
