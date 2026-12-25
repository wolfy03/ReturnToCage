// Sample the two paws of the 4x2 shoot atlas in their aimed pose.
// UV is mirrored by Sprite3D already. Body, feet and head stay upright.
uniform float arm_angle = 0.0;
uniform vec2 shoulder;
uniform vec2 grip;
uniform vec2 draw_paw;

bool paw(vec2 point, vec2 tip, vec2 elbow, float radius) {
	vec2 arm = tip - elbow;
	float t = clamp(dot(point - elbow, arm) / dot(arm, arm), 0.0, 1.0);
	return distance(point, elbow + arm * t) < mix(radius, 9.0, t);
}

bool arm_mask(vec2 point) {
	return paw(point, grip, vec2(146.0, 182.0), 13.0)
		|| paw(point, draw_paw, vec2(92.0, 183.0), 17.0);
}

vec4 pose_pixel(sampler2D atlas, vec2 uv) {
	if (arm_angle == 0.0) {
		return texture(atlas, uv);
	}
	vec2 size = vec2(1024.0, 512.0);
	vec2 point = mod(uv * size, 256.0);
	vec2 origin = uv * size - point;
	float c = cos(arm_angle);
	float s = sin(arm_angle);
	vec2 rest = shoulder + mat2(vec2(c, -s), vec2(s, c)) * (point - shoulder);
	if (arm_mask(rest)) {
		vec4 arm = texture(atlas, (origin + rest) / size);
		if (arm.a > 0.32) {
			return arm;
		}
	}
	if (arm_mask(point)) {
		// Continue the flank fur up behind the moving arms.
		point.y = 201.0 + (200.0 - point.y) * 0.42;
	}
	return texture(atlas, (origin + point) / size);
}
