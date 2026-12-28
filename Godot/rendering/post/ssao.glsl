#[compute]
#version 450
// Port of URP 17.3 SSAO.hlsl with this project's settings: InterleavedGradient noise, DepthNormals source,
// 12 samples, bilateral blur, orthographic. uv is bottom-up like in Unity.
layout(local_size_x = 8, local_size_y = 8) in;

layout(set = 0, binding = 0) uniform sampler2D depth_tex;     // nearest
layout(set = 0, binding = 1) uniform sampler2D normal_tex;    // nearest
layout(set = 0, binding = 2) uniform sampler2D src_tex;       // linear
layout(set = 0, binding = 3, rgba8) uniform restrict writeonly image2D dst_ao;
layout(set = 0, binding = 4, r8) uniform restrict writeonly image2D dst_final;

layout(push_constant, std430) uniform Params {
	vec4 right;   // xyz camera right in Unity world space, w half width
	vec4 up;      // xyz, w half height
	vec4 forward; // xyz, w mode: 0 ssao, 1 blur h, 2 blur v, 3 final
	vec2 size;
	float near;
	float far;
} pc;

const float INTENSITY = 0.5;
const float RADIUS = 0.25;
const float FALLOFF = 100.0;
const int SAMPLES = 12;
const float RND_U[12] = float[](0.0, 0.33984375, 0.75390625, 0.56640625, 0.984375, 0.07421875, 0.23828125, 0.640625, 0.359375, 0.5078125, 0.3828125, 0.984375);
const float RND_T[12] = float[](0.9296875, 0.76171875, 0.1333333, 0.015625, 0.0, 0.10546875, 0.640625, 0.74609375, 0.6796875, 0.3515625, 0.4921875, 0.125);

vec2 flip(vec2 uv) { return vec2(uv.x, 1.0 - uv.y); }
float raw_depth(vec2 uv) { return textureLod(depth_tex, flip(uv), 0.0).r; }
float eye_depth(float raw) { return pc.near + (1.0 - raw) * (pc.far - pc.near); }
vec3 position(vec2 uv, float d) {
	return pc.right.xyz * (uv.x * 2.0 - 1.0) * pc.right.w + pc.up.xyz * (uv.y * 2.0 - 1.0) * pc.up.w + pc.forward.xyz * d;
}

vec4 ssao(vec2 uv) {
	float raw = raw_depth(uv);
	if (raw < 0.00001) return vec4(0.0, vec3(0.5));
	float depth_o = eye_depth(raw);
	if (depth_o > FALLOFF) return vec4(0.0, vec3(0.5));
	vec3 nv = normalize(textureLod(normal_tex, flip(uv), 0.0).xyz * 2.0 - 1.0);
	vec3 n = pc.right.xyz * nv.x + pc.up.xyz * nv.y - pc.forward.xyz * nv.z;
	vec3 p = position(uv, depth_o);
	float ao = 0.0;
	for (int s = 0; s < SAMPLES; s++) {
		vec2 pix = uv * pc.size + float(s) * vec2(2.083, 4.867);
		float noise = fract(52.9829189 * fract(dot(pix, vec2(0.06711056, 0.00583715))));
		float u = fract(RND_U[s] + noise) * 2.0 - 1.0;
		float theta = (RND_T[s] + noise) * 6.28318530717958647693;
		float u2 = sqrt(1.0 - u * u);
		vec3 v = vec3(u2 * cos(theta), u2 * sin(theta), u) * sqrt((float(s) + 1.0) / float(SAMPLES));
		v *= sign(dot(n, v)) * RADIUS;
		vec3 q = p + v;
		vec2 uv_s = clamp(vec2(dot(q, pc.right.xyz) / pc.right.w, dot(q, pc.up.xyz) / pc.up.w) * 0.5 + 0.5, 0.0, 1.0);
		float raw_s = raw_depth(uv_s);
		float depth_s = eye_depth(raw_s);
		if (abs(depth_o - depth_s) >= RADIUS || raw_s <= 0.00001) continue;
		vec3 d = position(uv_s, depth_s) - p;
		ao += max(dot(d, n) - 0.004 * depth_o, 0.0) / (dot(d, d) + 0.0001);
	}
	float falloff = 1.0 - depth_o / FALLOFF;
	ao = pow(clamp(ao * RADIUS * INTENSITY * falloff * falloff / float(SAMPLES), 0.0, 1.0), 0.6);
	return vec4(ao, n * 0.5 + 0.5);
}

vec4 src(vec2 uv) { return textureLod(src_tex, flip(uv), 0.0); }
float compare(vec3 a, vec4 b) { return smoothstep(0.8, 1.0, dot(a, b.yzw * 2.0 - 1.0)); }

vec4 blur(vec2 uv, vec2 delta) {
	vec4 p0 = src(uv);
	vec4 p1a = src(uv - delta * 1.3846153846), p1b = src(uv + delta * 1.3846153846);
	vec4 p2a = src(uv - delta * 3.2307692308), p2b = src(uv + delta * 3.2307692308);
	vec3 n0 = p0.yzw * 2.0 - 1.0;
	float w0 = 0.2270270270;
	float w1a = compare(n0, p1a) * 0.3162162162, w1b = compare(n0, p1b) * 0.3162162162;
	float w2a = compare(n0, p2a) * 0.0702702703, w2b = compare(n0, p2b) * 0.0702702703;
	float s = p0.x * w0 + p1a.x * w1a + p1b.x * w1b + p2a.x * w2a + p2b.x * w2b;
	return vec4(s / (w0 + w1a + w1b + w2a + w2b), p0.yzw);
}

float blur_small(vec2 uv, vec2 d) {
	vec4 p0 = src(uv);
	vec3 n0 = p0.yzw * 2.0 - 1.0;
	float s = p0.x, w = 1.0;
	for (int i = 0; i < 4; i++) {
		vec4 p = src(uv + d * vec2((i & 1) == 0 ? -1.0 : 1.0, i < 2 ? -1.0 : 1.0));
		float wi = compare(n0, p);
		s += p.x * wi;
		w += wi;
	}
	return s / w;
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(px, ivec2(pc.size)))) return;
	vec2 uv = flip((vec2(px) + 0.5) / pc.size);
	vec2 texel = 1.0 / pc.size;
	int mode = int(pc.forward.w + 0.5);
	if (mode == 0) imageStore(dst_ao, px, ssao(uv));
	else if (mode == 1) imageStore(dst_ao, px, blur(uv, vec2(texel.x, 0.0)));
	else if (mode == 2) imageStore(dst_ao, px, blur(uv, vec2(0.0, texel.y)));
	else imageStore(dst_final, px, vec4(1.0 - blur_small(uv, texel)));
}
