shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;
// TextMeshPro/Distance Field (TMP_SDF.shader) without optional keywords.
uniform sampler2D atlas : filter_linear, repeat_disable;
uniform float atlas_width = 512.0;
uniform float gradient_scale = 6.0;
uniform float weight = 0.0;
uniform float outline_width = 0.0;
uniform float softness = 0.0;
uniform vec4 outline_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
varying vec4 v_color;

void vertex() {
	v_color = COLOR;
}

void fragment() {
	float texel = length(vec2(dFdx(UV.x), dFdy(UV.x))) * atlas_width;
	float scale = 1.41421356 * gradient_scale / max(texel, 1e-6);
	float bias = (0.5 - weight) + 0.5 / scale;
	float clip_at = (1.0 - outline_width - softness) * 0.5 - 0.5 / scale - weight;
	float c = texture(atlas, UV).r;
	if (c < clip_at) {
		discard;
	}
	float sd = (bias - c) * scale;
	float outline = outline_width * scale;
	float soft = softness * scale;
	float face_alpha = 1.0 - clamp((sd - outline * 0.5 + soft * 0.5) / (1.0 + soft), 0.0, 1.0);
	float outline_alpha = clamp(sd + outline * 0.5, 0.0, 1.0) * sqrt(min(1.0, outline));
	vec4 col = mix(vec4(v_color.rgb, 1.0), vec4(outline_color.rgb * outline_color.a, outline_color.a), outline_alpha);
	COLOR = col * face_alpha * v_color.a;
}
