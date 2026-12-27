shader_type spatial;
render_mode specular_disabled;

varying vec3 pos;
varying vec3 face;

void vertex() {
	pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	face = NORMAL;
}

float grain(vec2 cell) {
	vec3 a = fract(cell.xyx * vec3(0.1031,0.1030,0.0973));
	a += dot(a, a.yzx + 33.33);
	return fract((a.x + a.y) * a.z);
}

void fragment() {
	vec2 uv = abs(face.y) > 0.5 ? pos.xz : vec2(pos.x + pos.z, pos.y);
	vec2 p = floor(uv * 100.0);
	float speck = grain(p);
	float blotch = grain(floor(p * 0.18));
	float wear = 0.78 + 0.27 * speck + 0.16 * blotch;
	if (speck < 0.08 && blotch < 0.35) wear *= 0.52;
	vec3 color = COLOR.rgb * wear;
	ALBEDO = OUTPUT_IS_SRGB ? pow(color, vec3(1.0 / 2.2)) : color;
	ROUGHNESS = 0.87;
}
