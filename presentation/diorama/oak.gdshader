shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D foliage : source_color, filter_nearest;
varying float sunlight;

void vertex() {
	// Keep loose bark visible when both sprites share the gather marker's depth.
	VERTEX.z -= 0.005;
	float phase = MODEL_MATRIX[3].x * 0.7;
	float wind = sin(TIME * 1.52 - phase) + 0.38 * sin(2.43 * TIME - phase * 1.7);
	VERTEX.x += (1.0 - UV.y) * wind * 0.0115;
	sunlight = 0.5 + 0.5 * sin(TIME * 0.89 - phase);
}

void fragment() {
	vec4 pixel = texture(foliage, UV) * COLOR;
	float leaves = smoothstep(0.0, 0.08, pixel.g - pixel.r);
	float gap = sin(UV.x * 19.0 + UV.y * 11.0 + sunlight * 2.0) + cos(UV.y * 32.0 - TIME * 1.2);
	ALBEDO = pixel.rgb * (1.0 + vec3(0.25, 0.19, 0.04) * leaves * smoothstep(0.15, 1.9, gap));
	ALPHA = pixel.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
