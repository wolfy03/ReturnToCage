shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

uniform vec2 span;
uniform bool aligned;

void fragment() {
	// Measure in projected map pixels for an even stroke on the pitched plane.
	vec2 p = (UV - 0.5) * span;
	vec2 inset = span * 0.5 - abs(p);
	float edge = min(min(inset.x, inset.y), (inset.x + inset.y - 4.0) * 0.707);
	float stroke = 1.0 - smoothstep(1.3, 2.2, edge);
	float halo = 1.0 - smoothstep(1.5, 6.5, edge);
	vec3 tint = aligned ? vec3(0.68, 1.0, 0.25) : vec3(1.0, 0.60, 0.12);
	float opacity = (0.63 * stroke + 0.30 * halo + 0.05) * (aligned ? 1.0 : 0.65);
	opacity *= smoothstep(-0.2, 0.8, edge);
	ALBEDO = OUTPUT_IS_SRGB ? pow(tint, vec3(1.0 / 2.2)) : tint;
	ALPHA = opacity;
}
