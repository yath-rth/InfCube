#[compute]
#version 450
// Port of URP 17.3 UberPost.shader for the active volume stack: bloom, vignette, Neutral tonemapping, LDR LUT.
// Writes display-linear colour; Godot's Linear tonemapper then only applies the sRGB curve.
layout(local_size_x = 8, local_size_y = 8) in;

layout(set = 0, binding = 0, rgba16f) uniform restrict image2D color;
layout(set = 0, binding = 1) uniform sampler2D bloom;

layout(push_constant, std430) uniform Params {
	ivec2 size;
	float bloom_intensity;
	float vignette_intensity;  // Vignette.intensity * 3
	float vignette_smoothness; // Vignette.smoothness * 5
	float pad0;
	float pad1;
	float pad2;
} pc;

vec3 r11g11b10(vec3 c) {
	c = clamp(c, 1e-9, 65000.0);
	vec3 s = exp2(floor(log2(c)) - vec3(6.0, 6.0, 5.0));
	return floor(c / s) * s;
}

vec3 curve(vec3 x) {
	const float a = 0.2, b = 0.29, c = 0.24, d = 0.272, e = 0.02, f = 0.3;
	return ((x * (a * x + c * b) + d * e) / (x * (a * x + b) + d * f)) - e / f;
}

vec3 neutral(vec3 x) {
	vec3 white = 1.0 / curve(vec3(5.3));
	return curve(clamp(x, 0.0, 435.18712) * white) * white;
}

// The internal 32^3 LUT is neutral, but it is stored as 8 bit linear values and its 128 texel curves clamp at
// 127/128, which is why white comes out as 254 (tools/build_lut.py rebuilds the whole LUT).
vec3 lut_node(vec3 i) { return round(min(i / 31.0, 127.0 / 128.0) * 255.0) / 255.0; }
vec3 lut(vec3 c) {
	vec3 t = clamp(c, 0.0, 1.0) * 31.0;
	vec3 i = min(floor(t), 30.0);
	return mix(lut_node(i), lut_node(i + 1.0), t - i);
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(px, pc.size))) return;
	vec2 uv = (vec2(px) + 0.5) / vec2(pc.size);
	vec3 c = r11g11b10(imageLoad(color, px).rgb);
	c += textureLod(bloom, uv, 0.0).rgb * pc.bloom_intensity;
	vec2 dist = abs(uv - 0.5) * pc.vignette_intensity;
	c *= pow(clamp(1.0 - dot(dist, dist), 0.0, 1.0), pc.vignette_smoothness);
	imageStore(color, px, vec4(lut(neutral(c)), 1.0));
}
