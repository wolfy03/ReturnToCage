shader_type canvas_item;

// Work in the painting's coordinates, including when COVER crops the park.
const vec2 SIZE = vec2(1672.0, 941.0);
const vec2 SUN = vec2(226.0, 108.0);
uniform float wind_strength : hint_range(0.0, 1.5) = 1.0;
uniform float cloud_opacity : hint_range(0.0, 0.7) = 0.42;
uniform float sunlight : hint_range(0.0, 1.0) = 0.7;
instance uniform float night = 0.0;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

float seed(vec2 cell) {
	vec3 h = fract(cell.xyx * 0.1031);
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}

float noise2d(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(seed(cell), seed(cell + vec2(1, 0)), f.x),
			mix(seed(cell + vec2(0, 1)), seed(cell + vec2(1, 1)), f.x), f.y);
}

// Soft exclusions keep the road, parked truck and open cage still.
float outside_box(vec2 p, vec2 center, vec2 half_size) {
	vec2 d = abs(p - center) - half_size;
	return smoothstep(0.0, 32.0, max(d.x, d.y));
}

void fragment() {
	vec2 p = UV * SIZE;
	float trees = smoothstep(72.0, 190.0, p.y) * (1.0 - smoothstep(265.0, 410.0, p.y));
	float grass = smoothstep(462.0, 515.0, p.y);
	float edges = smoothstep(580.0, 800.0, abs(p.x - 836.0)) * smoothstep(90.0, 260.0, p.y);
	float weight = max(1.7 * trees, max(2.8 * grass, 4.6 * edges));
	weight *= outside_box(p, vec2(1280.0, 410.0), vec2(101.0, 53.0));
	weight *= outside_box(p, vec2(341.0, 674.0), vec2(197.0, 139.0));
	weight *= smoothstep(34.0, 100.0, distance(p, SUN));
	float phase = p.x * 0.016 - TIME * 1.7;
	float gust = 0.66 + 0.32 * sin(TIME * 0.83 - p.x * 0.006);
	float sway = sin(phase + p.y * 0.009) + 0.34 * sin(2.1 * phase - p.y * 0.023);
	vec2 shift = weight * gust * wind_strength * vec2(sway, 0.22 * sin(phase * 1.42));
	vec4 park = texture(TEXTURE, UV + shift / SIZE);

	// Drift two scales of wispy cloud behind the foliage.
	float sky = smoothstep(0.025, 0.15, park.b - park.r) * (1.0 - smoothstep(245.0, 350.0, p.y));
	if (sky > 0.0) {
		vec2 q = (p - vec2(10.0, 0.7) * TIME) / vec2(210.0, 64.0);
		float cloud = 0.61 * noise2d(q) + 0.26 * noise2d(q * 2.6) + 0.13 * noise2d(q * 6.5);
		park.rgb = mix(park.rgb, vec3(1.0, 0.985, 0.94), sky * cloud_opacity * smoothstep(0.47, 0.79, cloud));
	}

	vec2 ray = p - SUN;
	float cone = smoothstep(0.0, 105.0, ray.y) * (1.0 - smoothstep(170.0, 590.0, ray.y));
	float angle = (ray.x - 0.52 * ray.y) / (95.0 + max(0.0, ray.y));
	float shafts = smoothstep(-0.4, 1.5, sin(11.0 * angle + sin(TIME * 0.64)) + 0.56 * sin(19.0 * angle - TIME * 0.91));
	float beam = cone * shafts * (1.0 - smoothstep(0.42, 1.35, abs(angle)));
	float halo = (1.0 - smoothstep(26.0, 190.0, length(ray))) * (0.62 + 0.21 * sin(TIME * 1.2));
	park.rgb += (1.0 - night) * sunlight * vec3(1.0, 0.84, 0.45) * (0.10 * beam + 0.08 * halo);
	COLOR = tint * park;
	if (night > 0.0 && SCREEN_UV.y < 0.42) {
		// Keep the moon round when the window changes shape.
		vec2 pos = SCREEN_UV * SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE;
		vec2 ray_moon = pos - vec2(0.73 * SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 0.13);
		float radius = length(ray_moon);
		float glow = exp(-radius * 23.0);
		float disc = 1.0 - smoothstep(0.038, 0.040, radius);
		float crater = noise2d(ray_moon * 115.0) * noise2d(ray_moon * 61.0);
		vec2 grid = pos * 25.0;
		vec2 cell = floor(grid);
		float id = seed(cell);
		float star = length(fract(grid) - (0.16 + 0.68 * vec2(seed(cell + 5.0), seed(cell + 13.0))));
		float spark = step(0.72, id) * (1.0 - smoothstep(0.01, 0.066, star));
		spark *= 0.63 + 0.27 * sin(TIME * 1.8 + id * 76.0);
		vec3 sky_color = COLOR.rgb * mix(0.54, 1.0, smoothstep(0.0, 0.32, SCREEN_UV.y));
		sky_color += vec3(0.57, 0.74, 1.0) * (glow + spark * sky);
		sky_color = mix(sky_color, vec3(0.97, 0.99, 1.0) - 0.19 * crater, disc);
		COLOR.rgb = mix(COLOR.rgb, sky_color, night * (1.0 - smoothstep(0.28, 0.42, SCREEN_UV.y)));
	}
}
