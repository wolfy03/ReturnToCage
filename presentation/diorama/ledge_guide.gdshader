shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

uniform vec2 span;
uniform int direction;
uniform float arrow_x;

void fragment() {
	// Measure in projected map pixels for an even stroke on the pitched plane.
	vec2 p = (UV - 0.5) * span;
	vec2 inset = span * 0.5 - abs(p);
	float edge = min(min(inset.x, inset.y), (inset.x + inset.y - 4.0) * 0.707);
	float stroke = 1.0 - smoothstep(1.3, 2.2, edge);
	float halo = 1.0 - smoothstep(1.5, 6.5, edge);
	bool aligned = direction == 0;
	vec3 tint = aligned ? vec3(0.68, 1.0, 0.25) : vec3(1.0, 0.60, 0.12);
	float opacity = (0.63 * stroke + 0.30 * halo + 0.05) * (aligned ? 1.0 : 0.65);
	opacity *= smoothstep(-0.2, 0.8, edge);
	if (!aligned) {
		// A dark keyline keeps the gold arrow readable on sunlit grass.
		vec2 q = vec2(abs(p.x - arrow_x), p.y * float(direction));
		float head = max(-q.y - 1.0, q.x + q.y - 7.0);
		float stem = max(q.x - 2.5, abs(q.y + 3.0) - 4.0);
		float arrow = min(head, stem);
		float outline = 1.0 - smoothstep(1.3, 2.1, arrow);
		vec3 icon = mix(vec3(1.0, 0.78, 0.22), vec3(0.075, 0.032, 0.012), smoothstep(-0.4, 0.5, arrow));
		tint = mix(tint, icon, outline);
		opacity = max(opacity, outline);
	}
	ALBEDO = OUTPUT_IS_SRGB ? pow(tint, vec3(1.0 / 2.2)) : tint;
	ALPHA = opacity;
}
