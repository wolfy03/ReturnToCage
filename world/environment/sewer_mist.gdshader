shader_type canvas_item;

uniform vec4 mist_color : source_color = vec4(0.72, 0.82, 0.83, 0.24);
uniform float drift_speed : hint_range(0.0, 2.0) = 1.0;

// The untextured polygon extends upward from the floor surface.
varying vec2 local_position;

void vertex() {
	local_position = VERTEX;
}

float hash(vec2 p) {
	vec3 h = fract(p.xyx * 0.1031);
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), f.x), f.y);
}

void fragment() {
	// Slow banks carry finer, elongated wisps just above the concrete.
	float t = TIME * drift_speed;
	vec2 p = local_position / vec2(200.0, 40.0);
	float bank = noise2d(p - vec2(0.052, 0.012) * t);
	p.y += 0.8 * bank;
	float wisp = noise2d(p * vec2(2.1, 3.2) - vec2(0.19, -0.048) * t);
	float detail = noise2d(p * vec2(4.5, 6.5) - vec2(0.47, 0.11) * t + wisp);
	float density = 0.52 * bank + 0.34 * wisp + 0.14 * detail;
	float depth = 1.0 - smoothstep(0.0, 52.0 + 60.0 * bank, -local_position.y);
	float ends = 1.0 - smoothstep(712.0, 800.0, abs(local_position.x));
	COLOR *= vec4(mist_color.rgb, mist_color.a * ends * depth * (0.18 + 1.32 * density));
}
