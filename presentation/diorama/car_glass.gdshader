shader_type spatial;
render_mode specular_disabled;

varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	// Sky gradient, rubber edge seal and angled bands of light on the glass.
	float h = (local.y - 213.0) / 142.0;
	float stripe = local.x + 132.0 * h;
	float reflection = smoothstep(34.0, 40.0, stripe) - smoothstep(94.0, 100.0, stripe);
	reflection += 0.64 * (smoothstep(111.0,113.0,stripe) - smoothstep(124.0,126.0,stripe));
	vec3 sky = mix(vec3(0.022,0.052,0.074), vec3(0.13,0.29,0.39), h);
	sky += vec3(0.083,0.12,0.15) * reflection;
	if (h < 0.05 || h > 0.95 || abs(local.x) > 177.0 - 32.0 * h) sky *= 0.38;
	ALBEDO = OUTPUT_IS_SRGB ? pow(sky, vec3(1.0/2.2)) : sky;
}
