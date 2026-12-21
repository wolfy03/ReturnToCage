shader_type canvas_item;

// Lean the silhouette a little in the wind while the roots stay planted.
varying float sunlight;

void vertex() {
	float phase = MODEL_MATRIX[3].x * 0.007;
	float wind = sin(TIME * 1.52 - phase) + 0.38 * sin(2.43 * TIME - phase * 1.7);
	VERTEX.x += (1.0 - UV.y) * wind * 1.15;
	sunlight = 0.5 + 0.5 * sin(TIME * 0.89 - phase);
}

void fragment() {
	float leaves = smoothstep(0.0, 0.08, COLOR.g - COLOR.r);
	float gap = sin(UV.x * 19.0 + UV.y * 11.0 + sunlight * 2.0) + cos(UV.y * 32.0 - TIME * 1.2);
	COLOR.rgb *= 1.0 + vec3(0.25, 0.19, 0.04) * leaves * smoothstep(0.15, 1.9, gap);
}
