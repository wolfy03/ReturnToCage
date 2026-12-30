shader_type spatial;
render_mode cull_disabled;
// INSTANCE_CUSTOM.xyz = smooth crown normal, w = colour variation.
uniform vec3 dark : source_color = vec3(0.16, 0.33, 0.12);
uniform vec3 light : source_color = vec3(0.53, 0.68, 0.24);
uniform float fade = 1.0;
varying float vary;
varying vec3 crown;
void vertex() {
	vary = INSTANCE_CUSTOM.w;
	vec3 base = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float t = TIME * 1.3 + base.x * 0.25 + base.z * 0.2;
	VERTEX += vec3(sin(t), cos(t * 1.7 + vary * 6.0), sin(t * 1.3 + 2.0)) * 0.055 * (0.4 + UV.y);
	crown = (VIEW_MATRIX * vec4(normalize(INSTANCE_CUSTOM.xyz * 2.0 - 1.0), 0.0)).xyz;
}
void fragment() {
	// Leaves dissolve between the camera and the hero.
	float near = smoothstep(4.2, 7.4, -VERTEX.z);
	float grid = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
	if (fade > 0.5 && grid > near + 0.02) { discard; }
	vec3 color = mix(dark, light, vary);
	color *= 0.86 + 0.28 * UV.y;
	ALBEDO = color;
	NORMAL = normalize(mix(crown, FRONT_FACING ? NORMAL : -NORMAL, 0.28));
	ROUGHNESS = 0.8;
	SPECULAR = 0.2;
	BACKLIGHT = color * 0.45;
}
