shader_type spatial;
render_mode specular_disabled;

uniform bool path;
uniform vec2 brook_span;
uniform float fork_x = -1.0;
uniform bool stone;
uniform int road = 0;
uniform int forest_tile = -1;
uniform sampler2D forest_atlas : filter_nearest, repeat_disable;
uniform vec3 block_size;
uniform float edge;
uniform float height;
varying vec3 pos;
varying vec3 face;

void vertex() {
	pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	face = NORMAL;
}

float hash(vec2 p) {
	vec3 p3 = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(hash(i), hash(i + vec2(1,0)), f.x),
		mix(hash(i + vec2(0,1)), hash(i + vec2(1,1)), f.x), f.y);
}

// The upper half holds four square surfaces. Each strip below is its matching face.
// Fetch encoded RGB like the procedural colors and convert once at ALBEDO.
vec3 forest_top(int tile, vec2 coords) {
	ivec2 cell = ivec2(tile % 2, tile / 2);
	return texelFetch(forest_atlas, cell * 256 + ivec2(fract(coords) * 256.0), 0).rgb;
}

vec3 forest_side(float x, float below) {
	// Keep the leafy lip near the surface even on very deep ground blocks.
	float depth = below / min(100.0, block_size.y);
	float row = clamp(depth, 0.0, 0.99);
	float width = forest_tile >= 2 ? 192.0 : 360.0;
	// Break up the repeated foliage without moving the collision edge.
	float shade = noise(vec2(x * 0.014, 7.0));
	x += (shade - 0.5) * 15.0;
	if (forest_tile == 0) row += row * (1.0 - row) * (shade - 0.5) * 0.48;
	ivec2 pixel = ivec2(vec2(fract(x / width) * 512.0, row * 128.0));
	pixel.y += 512 + forest_tile * 128;
	vec3 color = texelFetch(forest_atlas, pixel, 0).rgb;
	return color * vec3(0.80, 0.92, 1.0) * (0.74 + shade * 0.26) * (1.0 - 0.75 * smoothstep(0.8, 1.6, depth));
}

void fragment() {
	bool top = face.y > 0.5;
	float below = (height - pos.y) * 100.0;
	vec2 uv = top ? pos.xz * 100.0 : vec2((pos.x + pos.z) * 100.0, below);
	vec2 p = floor(uv);
	float grain = hash(p);
	float fleck = noise(p * vec2(0.23, 0.36));
	float broad = noise(p * 0.024);
	float n = floor((grain * 0.13 + fleck * 0.41 + broad * 0.46) * 12.0) / 12.0;
	vec3 rgb;
	if (road > 0) {
		float wear = 0.72 + n * 0.44;
		float lane = abs(p.y);
		if (!path || !top || lane > 136.0) {
			// Cast curb stones. The approach to the works has painted hazard bands.
			float panel = mod(p.x, 78.0);
			rgb = vec3(0.63,0.62,0.58) * wear;
			if (panel < 2.0) rgb *= 0.53;
			if (panel == 2.0) rgb *= 1.18;
			if (!top) {
				rgb *= 0.78 - 0.42 * smoothstep(0.0, 38.0, below);
				if (below < 3.0) rgb *= 1.55;
				if (!path && road == 2 && below > 5.0 && below < 17.0)
					rgb = mix(vec3(0.22,0.18,0.17), vec3(0.97,0.57,0.13), step(15.0, mod(p.x + below, 30.0))) * wear;
			} else if (lane < 141.0 && path) rgb *= 0.48;
		} else {
			rgb = mix(vec3(0.18,0.21,0.25), vec3(0.46,0.47,0.48), n);
			if (grain > 0.96) rgb *= 1.26;
			if (lane > 121.0 && lane < 126.0) rgb = vec3(0.94,0.76,0.36) * wear;
			bool crossing = road == 1 && p.x >= 630.0 && p.x < 924.0;
			bool stripe = crossing ? mod(p.x, 42.0) < 24.0 && lane < 112.0 : lane < 5.0 && mod(p.x, 154.0) < 82.0;
			if (stripe && fleck > 0.16) rgb = vec3(0.89,0.87,0.76) * wear;
			if (road == 3) {
				float water = smoothstep(0.48,0.55,broad - abs(p.y - 76.0) * 0.006);
				rgb = mix(rgb, vec3(0.25,0.48,0.59) + 0.24 * noise(vec2(p.x*0.05, p.y*0.57 + TIME)), water);
				if (lane > 90.0 && mod(p.x, 340.0) < 86.0)
					rgb = vec3(0.14,0.17,0.20) * (mod(p.x, 9.0) < 4.0 ? 0.4 : 1.5);
			}
		}
	} else if (stone) {
		vec2 tile = p / vec2(47.0, 29.0);
		tile.x += mod(floor(tile.y), 2.0) * 0.5;
		vec2 seams = fract(tile);
		float wet = smoothstep(0.57, 0.7, broad + 0.15 * fleck);
		rgb = mix(vec3(0.13,0.22,0.25), vec3(0.49,0.55,0.53), n + 0.2 * hash(floor(tile)));
		rgb *= 1.0 - wet * 0.33;
		if (seams.x < 0.026 || seams.y < 0.04) rgb *= 0.48;
		else if (seams.y < 0.08) rgb *= 1.32;
		if (!top && below < 3.0) rgb *= 1.36;
	} else if (forest_tile >= 0 && !top) {
		rgb = forest_side(uv.x, below);
	} else if (forest_tile > 0) {
		rgb = forest_top(forest_tile, uv / vec2(192.0, 320.0) + 0.5) * vec3(0.66, 0.72, 0.76);
	} else {
		vec3 grass = mix(vec3(0.19,0.28,0.10), vec3(0.65,0.69,0.24), n);
		vec3 soil = mix(vec3(0.42,0.24,0.12), vec3(0.93,0.75,0.48), n);
		if (forest_tile == 0) {
			vec2 trail = uv / vec2(256.0, 520.0);
			trail.x += 0.03 * broad;
			trail.y += 0.45 + 0.08 * noise(vec2(p.x * 0.005, 1.0));
			grass = forest_top(0, trail) * vec3(0.61, 0.74, 0.89);
			soil = forest_top(1, trail) * vec3(0.66, 0.76, 0.89);
		}
		if (top) {
			float winding = sin(p.x * 0.016) * 11.0 + (broad - 0.5) * 62.0;
			float rim = abs(p.y + winding) + (fleck - 0.5) * 46.0;
			float verge = path ? smoothstep(68.0, 112.0, rim) : 1.0;
			if (fork_x >= 0.0 && p.y < 0.0) {
				// A second dirt track widens towards the opening in the hedge.
				float bend = sin(p.y * 0.033) * 9.0;
				float side = abs(p.x - fork_x + bend) + (fleck - 0.5) * 35.0;
				verge = min(verge, smoothstep(34.0, 71.0, side + p.y * 0.11));
			}
			rgb = mix(soil, grass, verge);
			if (fleck > 0.78 && grain > 0.33) rgb *= 1.08;
			if (path) {
				rgb *= 0.77 + 0.31 * smoothstep(0.32, 0.58, noise(p * 0.012 + 31.0));
				rgb *= 1.0 - 0.37 * smoothstep(125.0, 215.0, abs(p.y));
			}
			if (brook_span.y > 0.0) {
				// A shallow ford. Keep the dry banks and the gravel visible through the water.
				float shore = abs((p.x - brook_span.x) / brook_span.y + 0.04 * sin(p.y * 0.035) + (broad - 0.5) * 0.13);
				float wave = noise(vec2(p.x * 0.07, p.y * 0.18 - TIME * 1.7));
				vec3 water = mix(vec3(0.08,0.37,0.39), vec3(0.37,0.75,0.71), n);
				water += smoothstep(0.72,0.9,wave) * vec3(0.38,0.39,0.31);
				rgb = mix(water, rgb, smoothstep(0.24,0.36,shore));
			}
			if (forest_tile < 0 && edge - uv.y < 2.0) rgb *= 1.25;
		} else {
			rgb = mix(soil * 0.66, grass, step(below, 5.0 + fleck * 7.0));
			rgb *= 1.0 - smoothstep(5.0, 66.0, below) * 0.56;
		}
	}
	if (forest_tile >= 0 && !path) {
		float end = block_size.x * 0.5 - abs(pos.x - NODE_POSITION_WORLD.x) * 100.0;
		float rim = top ? block_size.z - (edge - uv.y) : block_size.y - below;
		// Clip only the outer corners of thin ledges and keep the landing surface continuous.
		float border = min(min(end, rim), (end + rim - 6.0) * 0.71);
		if (border < 0.0) discard;
		rgb *= 0.24 + 0.76 * smoothstep(0.6, 3.2, border);
	}
	ALBEDO = OUTPUT_IS_SRGB ? rgb : pow(rgb, vec3(2.2));
	ROUGHNESS = 1.0;
}
