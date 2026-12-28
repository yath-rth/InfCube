// URP/Lit, opaque, metallic 0, smoothness 0 (every Lit material of the project).
shader_type spatial;
render_mode cull_back, ambient_light_disabled, fog_disabled;

#include "urp.gdshaderinc"

uniform vec4 base_color : source_color = vec4(1.0);
uniform sampler2D base_map : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec3 emission = vec3(0.0); // HDR property: linear
// Mip 6 of the baked ReflectionProbe-0 (perceptual roughness 1), faces in Unity's order.
uniform samplerCube reflection_mip : filter_linear, repeat_disable;

void vertex() {
	v_receive_shadows = receive_shadows;
}

vec3 view_vector(mat4 projection, vec3 view) {
	return projection[3][3] > 0.5 ? vec3(0.0, 0.0, 1.0) : view;
}

void fragment() {
	float ao = unity_ssao(FRAGCOORD.xy, VIEWPORT_SIZE);
	vec3 albedo = base_color.rgb * texture(base_map, UV).rgb * 0.96; // OneMinusReflectivityMetallic(0)
	vec3 v = view_vector(PROJECTION_MATRIX, VIEW);
	vec3 r = to_unity(reflect(-v, NORMAL), INV_VIEW_MATRIX);
	// EnvironmentBRDF: surfaceReduction 1 / (1 + 1) times lerp(0.04, grazing 0.04, fresnel).
	vec3 gi = albedo * unity_ambient(to_unity(NORMAL, INV_VIEW_MATRIX)) + textureLod(reflection_mip, r, 0.0).rgb * 0.02;
	ALBEDO = albedo;
	EMISSION = gi * ao + emission;
}

void light() {
	float ao = mix(1.0, unity_ssao(FRAGCOORD.xy, VIEWPORT_SIZE), 0.25);
	vec3 radiance = LIGHT_COLOR / PI * clamp(dot(NORMAL, LIGHT), 0.0, 1.0)
			* mix(1.0, ATTENUATION, v_receive_shadows) * ao;
	vec3 v = view_vector(PROJECTION_MATRIX, VIEW);
	float loh = clamp(dot(LIGHT, normalize(LIGHT + v)), 0.0, 1.0);
	DIFFUSE_LIGHT += radiance;
	SPECULAR_LIGHT += radiance * 0.04 / (max(0.1, loh * loh) * 6.0); // DirectBRDFSpecular with roughness 1
}
