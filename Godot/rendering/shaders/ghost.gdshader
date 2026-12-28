// Ghost.shadergraph: unlit, transparent additive, double sided, depth write forced on, ZTest Less.
// BaseColor = Color * FresnelEffect(normalWS, viewWS, Strength); Strength is negative, so faces that look at the
// camera are the bright ones.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_always, cull_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.06603759527206421, 0.12538911402225494, 1.0, 1.0);
uniform float strength = 1.0;

varying vec3 v_normal;

void vertex() {
	v_normal = NORMAL;
}

void fragment() {
	// The graph uses the interpolated mesh normal; Godot's NORMAL is flipped on back faces.
	vec3 n = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(v_normal / vec3(
			dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz),
			dot(MODEL_MATRIX[1].xyz, MODEL_MATRIX[1].xyz),
			dot(MODEL_MATRIX[2].xyz, MODEL_MATRIX[2].xyz)), 0.0)).xyz);
	vec3 v = PROJECTION_MATRIX[3][3] > 0.5 ? vec3(0.0, 0.0, 1.0) : VIEW;
	ALBEDO = color.rgb * pow(max(1.0 - clamp(dot(n, v), 0.0, 1.0), 1e-4), strength);
	ALPHA = 1.0;
}
