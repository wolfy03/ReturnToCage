shader_type spatial;
render_mode blend_mix, cull_disabled, specular_schlick_ggx;

// Noise and crossed wave fields adapted from Medieval Water by GuoXiaoYao.
// CC0 1.0. Source and change notes in res://credits/credits.json.
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform float wave_scale = 0.85;
uniform float wave_speed = 0.58;
uniform vec3 wakes[4];
varying vec3 world;

float water_hash(vec2 uv) {
	// Stable across neighboring pixels, including large world coordinates.
	vec3 q = fract(uv.xyx * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float value_noise(vec2 uv) {
	vec2 i = floor(uv);
	vec2 f = fract(uv);

	float a = water_hash(i);
	float b = water_hash(i + vec2(1.0, 0.0));
	float c = water_hash(i + vec2(0.0, 1.0));
	float d = water_hash(i + vec2(1.0, 1.0));

	vec2 u = f * f * (3.0 - 2.0 * f);

	return mix(a, b, u.x) +
		   (c - a) * u.y * (1.0 - u.x) +
		   (d - b) * u.x * u.y;
}

float fbm(vec2 uv) {
	float value = 0.0;
	float amplitude = 0.5;
	float frequency = 1.0;

	for(int i = 0; i < 4; i++) {
		value += amplitude * value_noise(uv * frequency);
		uv = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * uv;
		frequency *= 2.0;
		amplitude *= 0.5;
	}

	return value;
}

float wave_noise(vec2 uv, float time) {
	float t = time * wave_speed;

	vec2 uv1 = uv * wave_scale + vec2(t * 0.3, t * 0.2);
	vec2 uv2 = uv * wave_scale * 1.3 + vec2(-t * 0.25, t * 0.35);

	float noise1 = fbm(uv1);
	float noise2 = fbm(uv2);

	return (noise1 + noise2) - 1.0;
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += 0.048 * wave_noise(world.xz * 0.46, TIME);
}

void fragment() {
	vec2 p = world.xz * vec2(0.65, 1.35);
	float wave = wave_noise(p, TIME);
	float wake = 0.0;
	for (int i = 0; i < 4; i++) {
		float r = distance(world.xz, wakes[i].xy);
		float ring = sin(r * 12.0 - TIME * 5.5 + wave * 3.4);
		wake += smoothstep(0.76, 0.99, ring) * (1.0 - smoothstep(0.38, 1.75, r)) * wakes[i].z;
	}
	// Perturb the view-space normal from the same field used for the crests.
	vec3 dx = dFdx(VERTEX), dy = dFdy(VERTEX);
	vec3 n = normalize(NORMAL);
	vec3 u = cross(dy, n), v = cross(n, dx);
	float det = dot(dx, u);
	float h = 0.039 * wave + 0.008 * wake;
	NORMAL = normalize(max(abs(det), 0.0000001) * n - sign(det) * (dFdx(h) * u + dFdy(h) * v));
	float raw = textureLod(depth_texture, SCREEN_UV, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV, raw) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, raw);
#endif
	vec4 behind = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float depth = max(0.0, VERTEX.z - behind.z / max(behind.w, 0.00001));
	float shore = 1.0 - smoothstep(0.04, 0.26, depth + wave * 0.24);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 tint = mix(vec3(0.09, 0.49, 0.43), vec3(0.012, 0.16, 0.26), smoothstep(0.1, 3.6, depth));
	tint = mix(tint, vec3(0.34, 0.69, 0.85), fresnel * 0.64);
	float crest = smoothstep(0.27, 0.48, wave);
	ALBEDO = mix(tint * (1.0 + 0.49 * wave), vec3(0.80, 0.98, 0.97), clamp(shore * 0.8 + crest * 0.34 + wake * 0.6, 0.0, 1.0));
	ALPHA = min(1.0, 0.62 + 0.29 * smoothstep(0.0, 2.5, depth) + wake * 0.3 + shore * 0.22);
	ROUGHNESS = 0.24;
	SPECULAR = 0.45;
}
