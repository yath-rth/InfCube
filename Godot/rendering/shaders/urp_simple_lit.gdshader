// URP/Simple Lit, opaque, without the _SPECULAR_COLOR keyword (specular is 0 in every material of the project).
shader_type spatial;
render_mode cull_back, ambient_light_disabled, fog_disabled;

#include "urp.gdshaderinc"

uniform vec4 base_color : source_color = vec4(1.0);
uniform vec3 emission = vec3(0.0); // HDR property: linear

void vertex() {
	v_receive_shadows = receive_shadows;
}

void fragment() {
	float ao = unity_ssao(FRAGCOORD.xy, VIEWPORT_SIZE);
	ALBEDO = base_color.rgb;
	EMISSION = base_color.rgb * unity_ambient(to_unity(NORMAL, INV_VIEW_MATRIX)) * ao + emission;
}

void light() {
	// Godot multiplies LIGHT_COLOR by PI. directAmbientOcclusion = lerp(1, ssao, 0.25).
	float ao = mix(1.0, unity_ssao(FRAGCOORD.xy, VIEWPORT_SIZE), 0.25);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * clamp(dot(NORMAL, LIGHT), 0.0, 1.0)
			* mix(1.0, ATTENUATION, v_receive_shadows) * ao;
}
