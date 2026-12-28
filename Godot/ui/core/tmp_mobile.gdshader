shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;
// TextMeshPro/Mobile/Distance Field without outline or underlay.
uniform sampler2D atlas : filter_linear, repeat_disable;
uniform float atlas_width = 512.0;
uniform float gradient_scale = 10.0;
uniform float weight = 0.0;
varying vec4 v_color;

void vertex() {
	v_color = COLOR;
}

void fragment() {
	float texel = length(vec2(dFdx(UV.x), dFdy(UV.x))) * atlas_width;
	float scale = 1.41421356 * gradient_scale / max(texel, 1e-6);
	float bias = (0.5 - weight) * scale - 0.5;
	COLOR = vec4(v_color.rgb * v_color.a, v_color.a) * clamp(texture(atlas, UV).r * scale - bias, 0.0, 1.0);
}
