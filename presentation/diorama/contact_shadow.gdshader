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
	if (any(lessThan(ground, bounds.xy)) || any(greaterThan(ground, bounds.zw))) {
		discard;
	}
	float r = length(UV * 2.0 - 1.0);
	float penumbra = 1.0 - smoothstep(0.38, 1.0, r);
	float core = 1.0 - smoothstep(0.05, 0.68, r);
	float rim = ring * (1.0 - smoothstep(0.035, 0.13, abs(r - 0.82)));
	ALBEDO = mix(vec3(0.046, 0.025, 0.034), vec3(0.85, 1.0, 0.42), rim);
	ALPHA = max(strength * (0.38 * penumbra + 0.22 * core), 0.92 * rim);
}
