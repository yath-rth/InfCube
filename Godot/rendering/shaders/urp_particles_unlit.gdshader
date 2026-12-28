// URP/Particles/Unlit, opaque, color mode Multiply. COLOR is the particle colour as authored (sRGB).
shader_type spatial;
render_mode unshaded, cull_back, fog_disabled;

#include "urp.gdshaderinc"

uniform vec4 base_color : source_color = vec4(1.0);

void fragment() {
	ALBEDO = base_color.rgb * srgb_to_linear(COLOR.rgb);
}
