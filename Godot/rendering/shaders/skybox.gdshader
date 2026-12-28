// SkyBox.shadergraph. The Voronoi "stars" branch of the graph is not connected to the output, and the Add node
// that once received it has 0 on that input, so _Stars_Color and _Particle_Size have no effect in Unity either.
//
// Drawn as a full screen quad instead of a Godot Sky: for an orthographic camera Unity renders the skybox with a
// projection whose x and y scales are both 1 (90 degrees across the width and across the height, whatever the
// aspect ratio), which Environment.sky_custom_fov cannot express. Verified against captures at 9:16, 16:9 (tools/compare.py) and 2526x1465.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 sky_color : source_color = vec4(0.7647059, 0.76124066, 0.18823528, 0.0);
uniform vec4 horizon_color : source_color = vec4(0.8, 0.2824634, 0.2588236, 0.0);
uniform float horizon_amt : hint_range(0.0, 1.0) = 0.673;

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 0.0, 1.0); // reversed z: 0 is the far plane
}

// Gradient nodes use perceptual blending: greys are interpolated in Oklab lightness, i.e. in cube root space.
float gradient_sky(float t) {
	float v = mix(pow(0.33153635263442993, 1.0 / 3.0), pow(0.9823529124259949, 1.0 / 3.0), clamp(t / (23130.0 / 65535.0), 0.0, 1.0));
	v = mix(v, 1.0, clamp((t - 23130.0 / 65535.0) / (1.0 - 23130.0 / 65535.0), 0.0, 1.0));
	return v * v * v;
}

float gradient_horizon(float t) {
	float v = mix(pow(0.18059295415878296, 1.0 / 3.0), 1.0, clamp((t - 4020.0 / 65535.0) / (1.0 - 4020.0 / 65535.0), 0.0, 1.0));
	return v * v * v;
}

void fragment() {
	vec2 p = SCREEN_UV * 2.0 - 1.0;
	vec3 dir = PROJECTION_MATRIX[3][3] > 0.5
			? vec3(p.x, -p.y, -1.0)
			: vec3(p.x / PROJECTION_MATRIX[0][0], -p.y / PROJECTION_MATRIX[1][1], -1.0);
	float y = normalize((INV_VIEW_MATRIX * vec4(dir, 0.0)).xyz).y;
	float h = max(y + horizon_amt, 0.0);
	ALBEDO = sky_color.rgb * gradient_sky(h * horizon_amt)
			+ horizon_color.rgb * gradient_horizon(horizon_amt * (1.0 - 0.68 * h));
}
