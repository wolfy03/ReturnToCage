shader_type spatial;
render_mode cull_disabled;
uniform vec3 hero = vec3(0.0, -100.0, 0.0);
varying float tip;
varying vec3 tint;
void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	tip = UV.y;
	tint = INSTANCE_CUSTOM.rgb;
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float gust = sin(TIME * 1.5 + base.x * 0.16 + base.z * 0.11) + 0.5 * sin(TIME * 3.7 + base.x * 0.5 - base.z * 0.4);
	vec3 bend = vec3(0.13, 0.0, 0.08) * gust;
	vec3 away = base - hero; away.y *= 0.5;
	float press = smoothstep(1.25, 0.2, length(away));
	bend += normalize(vec3(away.x, 0.001, away.z)) * press * 0.55 - vec3(0.0, press * 0.22, 0.0);
	at += bend * tip * tip;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(at, 1.0)).xyz;
	NORMAL = normalize(vec3(0.0, 1.0, 0.0) + NORMAL * 0.25);
}
void fragment() {
	if (-VERTEX.z < 1.6) { discard; }
	// UV.x marks a flower's yellow heart.
	ALBEDO = mix(tint * mix(0.42, 1.25, tip), vec3(0.85, 0.55, 0.08), step(0.5, UV.x));
	ROUGHNESS = 0.9;
	SPECULAR = 0.1;
	BACKLIGHT = tint * 0.35 * tip;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
}
