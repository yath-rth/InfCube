#[compute]
#version 450
// Port of URP 17.3 Bloom.shader (Gaussian filter, half resolution, bilinear upsampling).
layout(local_size_x = 8, local_size_y = 8) in;

layout(set = 0, binding = 0) uniform sampler2D src;
layout(set = 0, binding = 1) uniform sampler2D low;
layout(set = 0, binding = 2, rgba16f) uniform restrict writeonly image2D dst;

layout(push_constant, std430) uniform Params {
	ivec2 size;
	int mode; // 0 prefilter, 1 blur h (2x downsample), 2 blur v, 3 upsample
	float scatter;
	float threshold;
	float knee;
	float clamp_max;
	float pad;
} pc;

// The camera target is B10G11R11 in Unity; Direct3D truncates when it stores small floats.
vec3 r11g11b10(vec3 c) {
	c = clamp(c, 1e-9, 65000.0);
	vec3 s = exp2(floor(log2(c)) - vec3(6.0, 6.0, 5.0));
	return floor(c / s) * s;
}

vec3 tap(vec2 uv, vec2 texel) { return textureLod(src, min(uv, 1.0 - 0.5 * texel), 0.0).rgb; }

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(px, pc.size))) return;
	vec2 uv = (vec2(px) + 0.5) / vec2(pc.size);
	vec2 texel = 1.0 / vec2(textureSize(src, 0));
	vec3 c = vec3(0.0);
	if (pc.mode == 0) {
		c = min(r11g11b10(textureLod(src, uv, 0.0).rgb), pc.clamp_max);
		float b = max(c.r, max(c.g, c.b));
		float soft = clamp(b - pc.threshold + pc.knee, 0.0, 2.0 * pc.knee);
		soft = soft * soft / (4.0 * pc.knee + 1e-4);
		c = max(c * max(b - pc.threshold, soft) / max(b, 1e-4), 0.0);
	} else if (pc.mode == 1) {
		const float w[5] = float[](0.22702703, 0.19459459, 0.12162162, 0.05405405, 0.01621622);
		texel *= 2.0;
		c = tap(uv, texel) * w[0];
		for (int i = 1; i < 5; i++) {
			c += (tap(uv - vec2(texel.x * float(i), 0.0), texel) + tap(uv + vec2(texel.x * float(i), 0.0), texel)) * w[i];
		}
	} else if (pc.mode == 2) {
		vec2 a = vec2(0.0, 1.38461538 * texel.y), b = vec2(0.0, 3.23076923 * texel.y);
		c = tap(uv, texel) * 0.22702703 + (tap(uv - a, texel) + tap(uv + a, texel)) * 0.31621622
				+ (tap(uv - b, texel) + tap(uv + b, texel)) * 0.07027027;
	} else {
		c = mix(textureLod(src, uv, 0.0).rgb, textureLod(low, uv, 0.0).rgb, pc.scatter);
	}
	imageStore(dst, px, vec4(c, 1.0));
}
