// URP/Simple Lit, transparent, alpha blended with "preserve specular" (premultiplied, _ALPHAPREMULTIPLY_ON).
// Trail.mat has alpha 0, so like in Unity it draws nothing until its alpha is raised.
shader_type spatial;
render_mode blend_premul_alpha, depth_draw_never, cull_back, ambient_light_disabled, fog_disabled, shadows_disabled;

#include "urp.gdshaderinc"

uniform vec4 base_color : source_color = vec4(1.0);

const vec3 LIGHT_LINEAR = vec3(0.9, 0.7019704, 0.5575689); // 0.9 * 5000 K
const vec3 TO_LIGHT = vec3(0.32139377, 0.7660444, -0.55667046);

void fragment() {
	vec3 n = to_unity(NORMAL, INV_VIEW_MATRIX);
	ALBEDO = vec3(0.0);
	EMISSION = base_color.rgb * base_color.a * (unity_ambient(n) + LIGHT_LINEAR * max(0.0, dot(n, TO_LIGHT)));
	ALPHA = base_color.a;
	PREMUL_ALPHA_FACTOR = 1.0;
}
