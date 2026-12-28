shader_type canvas_item;
render_mode unshaded;
varying vec4 v_color;
// Unity samples the built-in UI sprites bilinearly from the nearest mip level (no trilinear filtering).
void fragment() {
	vec2 px = UV / TEXTURE_PIXEL_SIZE;
	vec2 dx = dFdx(px);
	vec2 dy = dFdy(px);
	float lod = 0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 1e-8));
	COLOR = v_color * textureLod(TEXTURE, UV, max(floor(lod + 0.5), 0.0));
}
void vertex() {
	v_color = COLOR;
}
