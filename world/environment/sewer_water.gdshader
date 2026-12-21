shader_type canvas_item;

// Coordinates follow the original painting through COVER scaling and cropping.
const vec2 ART_SIZE = vec2(1672.0, 941.0);
const vec3 GOLD = vec3(1.0, 0.72, 0.38);
const vec3 WATER = vec3(0.40, 0.73, 0.80);

uniform float flow_speed : hint_range(0.0, 2.0) = 1.0;
uniform float glint_strength : hint_range(0.0, 2.0) = 1.0;
uniform float drip_strength : hint_range(0.0, 1.0) = 0.85;
instance uniform vec3 since_impact = vec3(-0.83, -2.78, -4.78);

varying vec4 tint;

void vertex() {
	tint = COLOR;
}

// A bead gathers under the stone, accelerates, then spreads into a shallow ring.
vec3 drip(vec2 p, float height, float seconds) {
	if (abs(p.x) > 24.0 || p.y < -6.0 || p.y > height + 6.0) {
		return vec3(0.0);
	}
	float fall = sqrt(height / 880.0);
	float elapsed = fall + seconds;
	if (seconds < 0.0) {
		float growth = smoothstep(-0.32, 0.0, elapsed);
		float t = max(elapsed, 0.0);
		vec2 d = p - vec2(0.0, 2.0 * growth + 880.0 * t * t);
		d.y /= 1.25 + 2.8 * t;
		float bead = 1.0 - smoothstep(1.0, 2.35, length(d));
		float sparkle = 1.0 - smoothstep(0.0, 1.55, length(d + vec2(0.45, 0.6)));
		return growth * (0.58 * WATER * bead + 0.72 * GOLD * sparkle);
	}
	float impact = seconds / 0.56;
	if (impact >= 1.0) {
		return vec3(0.0);
	}
	vec2 d = vec2(p.x, (p.y - height) * 5.0);
	float radius = 22.0 * impact * (2.0 - impact);
	float ring = 1.0 - smoothstep(0.0, 4.4, abs(length(d) - radius));
	return mix(GOLD, WATER, impact) * ring * 0.56 * (1.0 - impact);
}

// Short horizontal wave fronts move out of the tunnel and over both lips.
vec3 surface(vec2 p, float time) {
	float broad = sin(p.y * 0.48 - time * 3.4 + sin(p.x * 0.07 + time * 1.2));
	float fine = sin(p.y * 1.07 - time * 6.1 + p.x * 0.12 + broad);
	float crest = smoothstep(0.44, 0.99, 0.6 * broad + 0.4 * fine);
	float light = 1.0 - smoothstep(3.0, 46.0, abs(p.x + 9.0 * fine));
	return mix(WATER * 0.12, GOLD * 0.42, light) * crest * glint_strength;
}

void fragment() {
	vec2 p = UV * ART_SIZE;
	vec2 shift = vec2(0.0);
	vec3 shine = vec3(0.0);
	float time = TIME * flow_speed;

	if (p.x > 150.0 && p.x < 355.0 && p.y > 580.0 && p.y < 640.0) {
		// The far shore slopes toward the right. The front edge follows the arch.
		float shore = 584.0 + 0.00065 * pow(max(p.x - 155.0, 0.0), 2.0);
		float pool = smoothstep(shore, shore + 5.0, p.y)
				* (1.0 - smoothstep(119.0, 126.0, distance(p, vec2(251.0, 506.0))));
		vec2 q = p - vec2(263.0, 610.0);
		shift = pool * vec2(3.8 * sin(q.y * 0.51 - time * 3.5 + q.x * 0.035),
				1.2 * sin(q.y * 0.29 - time * 2.7 + sin(q.x * 0.08 + time)));
		shine = pool * surface(q, time);
	}

	bool left = p.x < 300.0;
	vec2 lip = left ? vec2(149.0, 781.0) : vec2(1461.0, 690.0);
	vec2 q = p - lip;
	float width = left ? 55.0 : 40.0;
	if (abs(q.x) < width && q.y > -17.0 && q.y < 160.0) {
		float edge = 1.0 - smoothstep(width * 0.62, width, abs(q.x));
		float top = edge * smoothstep(-17.0, -6.0, q.y) * (1.0 - smoothstep(0.0, 5.0, q.y));
		float stream = edge * smoothstep(-1.0, 7.0, q.y) * (1.0 - smoothstep(25.0, 160.0, q.y));
		float t = time + (left ? 1.7 : 0.0);
		// Stretch the pattern as it falls so the water gathers speed.
		float y = q.y / (1.0 + 0.003 * q.y) - t * 66.0;
		float strand = sin(0.81 * q.x + 1.6 * sin(0.24 * q.x) + 0.8 * sin(0.08 * y + 0.32 * q.x));
		float pulse = sin(0.13 * y + 1.7 * sin(0.39 * q.x) + strand);
		shift = top * vec2(3.2 * sin(q.y * 0.72 - t * 3.0), 0.85 * sin(t * 3.4 + q.x * 0.1))
				+ stream * vec2(1.1 * strand, 3.0 * pulse);
		shine = top * surface(q, t);
		shine += stream * WATER * (0.026 + 0.14 * smoothstep(0.45, 1.0, strand) * smoothstep(-0.5, 1.0, pulse));
	}

	// The local water scene drives the same impact times as the audio players.
	if (p.x < 300.0 || p.x > 1400.0) {
		shine += drip_strength * (
				drip(p - vec2(236.0, 380.0), 228.0, since_impact.x)
				+ drip(p - vec2(179.0, 663.0), 113.0, since_impact.y)
				+ drip(p - vec2(1454.0, 572.0), 112.0, since_impact.z));
	}

	COLOR = tint * (texture(TEXTURE, UV + shift / ART_SIZE) + vec4(shine, 0.0));
}
