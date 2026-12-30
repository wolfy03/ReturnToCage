shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;
uniform sampler2D depth_texture : hint_depth_texture, filter_linear_mipmap;
varying vec3 world;
float wave(vec2 p, float t) {
	return sin(p.x * 0.9 + t) * 0.5 + sin(p.y * 1.3 - t * 1.2 + p.x * 0.5) * 0.35 + sin((p.x + p.y) * 2.6 + t * 1.9) * 0.18;
}
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += wave(world.xz * 0.8, TIME) * 0.035;
}
void fragment() {
	float e = 0.08;
	float h = wave(world.xz, TIME);
	vec3 n = normalize(vec3(h - wave(world.xz + vec2(e, 0), TIME), 1.4, h - wave(world.xz + vec2(0, e), TIME)));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float raw = texture(depth_texture, SCREEN_UV).x;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV, raw) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, raw);
#endif
	vec4 behind = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float thick = max(0.0, VERTEX.z - behind.z / behind.w);
	float foam = smoothstep(0.24, 0.06, thick + h * 0.06);
	ALBEDO = mix(mix(vec3(0.13, 0.36, 0.36), vec3(0.030, 0.150, 0.200), smoothstep(0.2, 3.5, thick)), vec3(0.85, 0.93, 0.90), foam * 0.8);
	ALPHA = mix(0.55, 0.92, smoothstep(0.0, 2.5, thick));
	ROUGHNESS = 0.07;
	SPECULAR = 0.6;
}
