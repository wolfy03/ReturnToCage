shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D painting : source_color, filter_linear, repeat_disable;

float grain(vec2 cell) {
	vec3 p = fract(cell.xyx * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void fragment() {
	// Sample on the orchard's pixel grid, anchored to the art as the camera moves.
	vec2 grid = vec2(342.0, 228.0);
	vec2 cell = floor(UV * grid);
	vec2 uv = (cell + 0.5) / grid;
	vec4 paint = texture(painting, uv);
	// Break up the join before the upright sprite intersects the ground.
	float edge = uv.y + 0.032 * (grain(floor(cell / 5.0)) - 0.5)
		+ 0.026 * (grain(cell) - 0.5);
	float fade = smoothstep(0.835, 0.94, edge);
	float shade = smoothstep(0.53, 0.86, uv.y);
	vec3 color = paint.rgb * mix(vec3(0.78, 0.81, 0.84), vec3(0.40, 0.37, 0.34), shade);
	ALBEDO = color * COLOR.rgb;
	ALPHA = paint.a * COLOR.a * (1.0 - fade);
}
