shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

uniform float strength = 1.0;
uniform float ring = 0.0;
uniform vec4 bounds = vec4(-10000.0, -10000.0, 10000.0, 10000.0);
varying vec2 ground;

void vertex() {
	ground = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	// Clip the shadow to its surface, but keep the player's locator intact at the lip.
	bool on_surface = all(greaterThanEqual(ground, bounds.xy)) && all(lessThanEqual(ground, bounds.zw));
	float r = length(UV * 2.0 - 1.0);
	float penumbra = 1.0 - smoothstep(0.38, 1.0, r);
	float core = 1.0 - smoothstep(0.05, 0.68, r);
	// The dark keyline separates the unlit marker from pale surfaces.
	float dist = abs(r - 0.77);
	float aa = clamp(fwidth(r) * 0.55, 0.015, 0.09);
	float rim = ring * (1.0 - smoothstep(0.075 - aa, 0.075 + aa, dist));
	float outline = ring * (1.0 - smoothstep(0.155 - aa, 0.155 + aa, dist));
	ALBEDO = mix(vec3(0.046, 0.025, 0.034), vec3(1.0, 0.98, 0.60), rim);
	float contact = on_surface ? strength * (0.38 * penumbra + 0.22 * core) : 0.0;
	ALPHA = max(contact, max(0.84 * outline, rim));
}
