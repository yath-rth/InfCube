// Shared pieces of URP's lighting model with this project's baked lighting data.
// Vectors are converted to Unity space (left handed, z negated) before they touch baked data.

instance uniform float receive_shadows : hint_range(0.0, 1.0) = 1.0; // MeshRenderer.receiveShadows
uniform sampler2D ssao_texture : filter_nearest, repeat_disable, hint_default_white;
varying flat float v_receive_shadows;

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

// RenderSettings.ambientProbe as baked into the scene, times GammaToLinear(ambientIntensity 0.9).
// The game never calls DynamicGI.UpdateEnvironment, so it does not follow the random sky colours.
vec3 unity_ambient(vec3 n) {
	const vec3 c0 = vec3(0.201439917, 0.216261566, 0.4242907);
	const vec3 c1 = vec3(0.201080382, 0.222028837, 0.243111715);
	const vec3 c2 = vec3(0.0177906863, 0.07109714, 0.135719746);
	const vec3 c3 = vec3(-0.03761771, -0.07109714, 0.0824445039);
	const vec3 c4 = vec3(-0.00371514237, -0.00275943382, -0.0180143677);
	const vec3 c5 = vec3(0.003715149, 0.00275944034, 0.01801437);
	const vec3 c6 = vec3(-0.016633613, -0.0148516288, -0.0300326217);
	const vec3 c8 = vec3(-0.06223019, -0.04455492, 0.0455668867);
	return max(vec3(0.0), c0 - c6 + c3 * n.x + c1 * n.y + c2 * n.z
			+ c4 * n.x * n.y + c5 * n.y * n.z + 3.0 * c6 * n.z * n.z + c8 * (n.x * n.x - n.y * n.y));
}

// Result of URP's SSAO renderer feature (see post/ssao.glsl). 1.0 while the pass is not running.
float unity_ssao(vec2 frag_coord, vec2 viewport) {
	if (textureSize(ssao_texture, 0) != ivec2(viewport + 0.5)) {
		return 1.0;
	}
	return texelFetch(ssao_texture, ivec2(frag_coord), 0).r;
}

vec3 to_unity(vec3 view_dir, mat4 inv_view) {
	vec3 w = normalize((inv_view * vec4(view_dir, 0.0)).xyz);
	return vec3(w.x, w.y, -w.z);
}
