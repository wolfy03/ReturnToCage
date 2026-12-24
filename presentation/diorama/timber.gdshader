shader_type spatial;
render_mode specular_disabled;

varying vec3 wood;
varying float phase;

void vertex() {
	// Mostly lengthwise grain. Scale texture detail in object space so
	// even thin pickets keep a few visible lines at the normal zoom.
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	wood = VERTEX * size * 100.0;
	if (size.x > max(size.y, size.z)) wood = wood.yxz;
	if (size.z > max(size.x, size.y)) wood = wood.xzy;
	phase = float(INSTANCE_ID) * 3.7;
}

void fragment() {
	vec2 grain = vec2(wood.x + wood.z, wood.y);
	float swirl = grain.x + sin(grain.y * 0.17 + phase) * 0.33;
	float fiber = fract(sin(floor(swirl * 1.3) * 8.37 + phase) * 91.47);
	float wear = fract(sin(dot(floor(grain), vec2(12.31, 27.6))) * 319.3);
	float tone = 0.62 + fiber * 0.47 + 0.22 * wear;
	vec3 albedo = COLOR.rgb * tone;
	ALBEDO = OUTPUT_IS_SRGB ? pow(albedo, vec3(1.0 / 2.2)) : albedo;
	ROUGHNESS = 1.0;
}
