shader_type canvas_item;

uniform float strength : hint_range(0.0, 1.5) = 0.85;
varying vec2 point;

void vertex() {
	point = VERTEX;
}

void fragment() {
	// Project soft gaps between branches diagonally down from the sunlit sky.
	float depth = point.y / 720.0;
	float x = (point.x - 980.0 + 0.52 * point.y) / (1.0 + depth * 0.45);
	float drift = 0.7 * sin(TIME * 0.66) + 0.36 * sin(TIME * 1.18 + x * 0.011);
	float bands = sin(x * 0.023 + drift) + 0.62 * sin(x * 0.046 - 0.5 * drift);
	float shafts = smoothstep(0.12, 1.38, bands) + 0.28 * smoothstep(0.6, 1.0, sin(x * 0.139 + drift));
	float veil = 1.0 - smoothstep(0.16, 0.83, depth);
	float glow = 1.0 - smoothstep(25.0, 245.0, distance(point, vec2(980.0, 120.0)));
	float light = 0.17 * glow + veil * (0.024 + 0.11 * shafts);
	// Inherit the sky color and fade the shafts as daylight recedes.
	COLOR *= vec4(1.0, 0.94, 0.63, strength * light * COLOR.g);
}
