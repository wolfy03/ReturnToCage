shader_type spatial;
// COLOR: r = path, g = shore, b = shade under trees.
varying vec3 world;
float hash(vec2 p) { vec3 q = fract(vec3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float broad = noise(world.xz * 0.09) * 0.6 + noise(world.xz * 0.31) * 0.4;
	mat2 turn = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	vec2 spun = turn * world.xz;
	float grain = noise(spun * 1.9) * 0.65 + noise(world.xz * 4.3) * 0.35;
	float fine = noise(spun * 9.0);
	vec3 grass = mix(vec3(0.105, 0.215, 0.040), vec3(0.235, 0.345, 0.065), broad) * (0.80 + 0.34 * grain);
	vec3 leaf = mix(vec3(0.165, 0.110, 0.045), vec3(0.260, 0.185, 0.070), grain) * (0.75 + 0.5 * fine);
	vec3 dirt = mix(vec3(0.400, 0.275, 0.160), vec3(0.520, 0.385, 0.240), broad) * (0.82 + 0.26 * fine);
	dirt = mix(dirt, vec3(0.42, 0.38, 0.33), smoothstep(0.80, 0.88, noise(world.xz * 3.6)) * 0.8);
	vec3 sand = vec3(0.44, 0.37, 0.24) * (0.8 + 0.3 * fine);
	float edge = (grain - 0.5) * 0.8;
	vec3 color = mix(grass, leaf, smoothstep(0.35, 0.75, COLOR.b + edge) * 0.7);
	color = mix(color, dirt, smoothstep(0.38, 0.62, COLOR.r + edge));
	color = mix(color, sand, smoothstep(0.35, 0.65, COLOR.g + edge));
	color *= mix(1.0, 0.45, COLOR.g * (1.0 - smoothstep(-2.8, -1.2, world.y)));
	ALBEDO = color;
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
}
