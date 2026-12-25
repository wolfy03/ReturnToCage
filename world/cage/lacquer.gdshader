shader_type spatial;
render_mode specular_disabled;

varying vec3 local;
varying vec3 dims;
varying float seed;

void vertex() {
	dims = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	local = VERTEX;
	seed = float(INSTANCE_ID) * 3.77;
}

void fragment() {
	vec3 p = floor(local * dims * 64.0);
	vec2 grain = vec2(p.x, p.y + p.z);
	float line = floor(grain.y + sin(grain.x * 0.066 + seed) * 0.85);
	float fiber = fract(sin(line * 31.23 + seed) * 731.1);
	float fleck = fract(sin(dot(grain,vec2(32.04,7.03))) * 363.17);
	vec3 inset = (0.5 - abs(local)) * dims;
	float edge = max(min(inset.x,inset.y), min(max(inset.x,inset.y),inset.z));
	float trim = 1.0 - smoothstep(0.0, 0.021, edge);
	float tone = 0.75 + 0.22 * fiber + 0.15 * fleck;
	vec3 tint = COLOR.rgb * tone + (0.06 + COLOR.rgb * 0.21) * trim;
	ALBEDO = OUTPUT_IS_SRGB ? pow(tint,vec3(1.0/2.2)) : tint;
	ROUGHNESS = 0.87;
}
