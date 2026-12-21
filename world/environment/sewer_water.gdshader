shader_type canvas_item;

// Coordinates follow the original painting through COVER scaling and cropping.
const vec2 ART_SIZE = vec2(1672.0, 941.0);
const vec3 GOLD = vec3(1.0, 0.72, 0.38);
const vec3 WATER = vec3(0.40, 0.73, 0.80);

uniform float flow_speed : hint_range(0.0, 2.0) = 1.0;
uniform float glint_strength : hint_range(0.0, 2.0) = 1.0;
uniform float drip_strength : hint_range(0.0, 1.0) = 0.85;
uniform float dust_strength : hint_range(0.0, 1.5) = 0.85;
uniform float lamp_flicker : hint_range(0.0, 1.0) = 0.85;
uniform float beam_shimmer : hint_range(0.0, 1.0) = 0.8;
instance uniform vec3 since_impact = vec3(-0.83, -2.78, -4.78);

varying vec4 tint;
varying float lamp_delta;

void vertex() {
	tint = COLOR;

	// One soft dip per nine-second window. Jitter the onset and vary the
	// recovery so consecutive dips stay at least five seconds apart.
	float window = floor(TIME / 9.0);
	vec2 variation = fract(sin((window + 1.0) * vec2(12.9898, 78.233)) * 4375.8545);
	float age = mod(TIME, 9.0) - (2.5 + 4.0 * variation.x);
	float dip = smoothstep(0.0, 0.12, age) * (1.0 - smoothstep(0.12, 0.42, age));
	float echo = 1.0 - smoothstep(0.0, 0.15, abs(age - 0.48));
	float dimming = mix(0.13, 0.21, variation.y) * dip + 0.07 * variation.y * echo;
	float wander = 0.024 * sin(TIME * 1.54) + 0.015 * sin(TIME * 2.87 + 1.3);
	lamp_delta = beam_shimmer * wander - lamp_flicker * dimming;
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

// A drifting grid keeps each mote within its own cell, even during a sway.
// The two scales travel independently so the dust never moves as one sheet.
float motes(vec2 p, float spacing, float time) {
	vec2 cell = p / spacing;
	vec3 seed = fract(floor(cell).xyx * vec3(0.1031, 0.1030, 0.0973));
	seed += dot(seed, seed.yzx + 33.33);
	vec3 rnd = fract((seed.xxy + seed.yzz) * seed.zyx);
	float phase = rnd.z * TAU + time * (0.48 + 0.52 * rnd.x);
	vec2 sway = vec2(sin(phase), cos(phase * 0.77 + rnd.y * TAU));
	vec2 center = 0.5 + (rnd.xy - 0.5) * 0.54 + sway * 0.14;
	float d = length(fract(cell) - center) * spacing;
	float radius = mix(1.1, 2.6, rnd.z);
	float core = 1.0 - smoothstep(0.0, radius, d);
	float halo = 1.0 - smoothstep(0.0, 2.2 * radius, d);
	return (core + 0.16 * halo) * (0.64 + 0.36 * sin(phase * 1.3));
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

	// Dim the painted light and suspended dust together. Only the bright
	// openings in the grate respond at full strength.
	vec4 wall = texture(TEXTURE, UV + shift / ART_SIZE);
	vec2 light = p - vec2(836.0, 112.0);
	float illumination = 0.0;
	if (abs(light.x) < 160.0 && abs(light.y + 18.0) < 50.0) {
		float radius = length((light + vec2(0.0, 18.0)) / vec2(154.0, 48.0));
		illumination = (1.0 - smoothstep(0.55, 1.0, radius)) * smoothstep(0.27, 0.92, wall.r);
	}
	float width_at_y = 94.0 + 0.51 * light.y;
	float shimmer = 0.0;
	if (light.y > 0.0 && light.y < 490.0 && abs(light.x) < width_at_y) {
		float beam = 1.0 - smoothstep(width_at_y * 0.42, width_at_y, abs(light.x));
		beam *= smoothstep(0.0, 30.0, light.y) * (1.0 - smoothstep(235.0, 490.0, light.y));
		illumination = max(illumination, 0.62 * beam);
		// Bands fan out from the grate and drift across the fixed masonry.
		float angle = light.x / width_at_y;
		float rays = sin(12.0 * angle + 1.25 * sin(TIME * 0.94) + 0.004 * light.y);
		rays += 0.54 * sin(21.0 * angle - TIME * 1.31);
		shimmer = 0.031 * beam_shimmer * beam * rays;
		float dust = motes(p - vec2(2.5, 6.5) * TIME, 54.0, TIME);
		dust += 0.65 * motes(p + vec2(3.2, 2.4) * TIME, 76.0, TIME * 0.74);
		shine += vec3(0.46, 0.39, 0.26) * beam * dust * dust_strength;
	}

	wall.rgb += shine;
	wall.rgb *= 1.0 + illumination * lamp_delta + shimmer * vec3(1.0, 0.86, 0.58);
	COLOR = tint * wall;
}
