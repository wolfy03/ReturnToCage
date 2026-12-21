shader_type canvas_item;

// Anchor the tree bases and the ground beneath the bushes.
uniform float anchor : hint_range(0.0, 1.0) = 0.72;
uniform float bend_depth : hint_range(0.01, 1.0) = 0.54;
uniform float sway_pixels : hint_range(0.0, 12.0) = 7.0;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

// Wrap the lattice horizontally to match the repeating forest layers.
float seed(vec2 p, float cells) {
	p.x = mod(p.x, cells);
	vec3 h = fract(p.xyx * 0.1031);
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}

float canopy(vec2 p, float cells) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(seed(i, cells), seed(i + vec2(1, 0), cells), f.x),
			mix(seed(i + vec2(0, 1), cells), seed(i + vec2(1, 1), cells), f.x), f.y);
}

void fragment() {
	float height = 1.0 - smoothstep(anchor - bend_depth, anchor, UV.y);
	// Integer spatial frequencies keep both edges of each parallax tile in phase.
	float x = UV.x * TAU;
	float breeze = sin(1.52 * TIME - 2.0 * x) + 0.38 * sin(2.43 * TIME - 5.0 * x);
	float gust = 0.63 + 0.28 * sin(0.74 * TIME - x);
	vec2 uv = UV;
	uv.x = fract(uv.x - TEXTURE_PIXEL_SIZE.x * sway_pixels * height * gust * breeze);
	vec4 tree = texture(TEXTURE, uv);
	// Break up the flat canopy with moving patches of warm light.
	if (tree.a > 0.0 && tree.g > tree.r + 0.09 && height > 0.0) {
		vec2 p = uv * vec2(24.0, 18.0);
		float light = canopy(p - vec2(0.21 * TIME, 0.15 * breeze), 24.0);
		float flecks = canopy(p * 4.0 + 0.24 * breeze, 96.0);
		float sun = smoothstep(0.42, 0.88, 0.57 * light + 0.43 * flecks);
		tree.rgb += height * (vec3(0.105, 0.115, 0.028) * sun - 0.026);
	}
	COLOR = tint * tree;
}
