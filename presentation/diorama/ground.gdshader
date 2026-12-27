shader_type spatial;
render_mode specular_disabled;

uniform bool path;
uniform vec2 brook_span;
uniform float fork_x = -1.0;
uniform bool stone;
uniform int road = 0;
uniform float sidewalk_width;
uniform int forest_tile = -1;
uniform sampler2D forest_atlas : filter_nearest, repeat_disable;
uniform vec3 block_size;
uniform float edge;
uniform bool ledge;
varying float below;
varying vec3 pos;
varying vec3 face;

void vertex() {
	pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	face = NORMAL;
	below = block_size.y * 0.5 - VERTEX.y * 100.0;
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

vec3 forest_side(float x) {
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

	vec2 uv = top ? pos.xz * 100.0 : vec2((pos.x + pos.z) * 100.0, below);
	vec2 p = floor(uv);
	float grain = hash(p);
	float fleck = noise(p * vec2(0.23, 0.36));
	float broad = noise(p * 0.024);
	float n = floor((grain * 0.13 + fleck * 0.41 + broad * 0.46) * 12.0) / 12.0;
	vec3 rgb;
	if (road == 3) {
		// A shallow runnel and broken reflections of daylight through the grate.
		float flow = noise(vec2(p.x * 0.078 - TIME, p.y * 0.34));
		float channel = 57.0 - 238.0 * smoothstep(1240.0, 1505.0, p.x);
		float bank = abs(p.y - channel + 19.0 * sin(p.x * 0.012) + 15.0 * broad);
		float water = 1.0 - smoothstep(54.0, 61.0, bank + 6.0 * fleck);
		float light = smoothstep(0.15, 0.24, fract((p.x - 0.38 * p.y + flow * 6.0) / 94.0));
		rgb = mix(vec3(0.17,0.24,0.26), vec3(0.52,0.56,0.49), n);
		rgb *= 0.56 + 0.44 * smoothstep(-215.0,-90.0,p.y);
		rgb = mix(rgb, vec3(0.09,0.29,0.35) + vec3(0.31,0.48,0.47) * flow, water);
		rgb *= 0.64 + 0.52 * light;
		rgb += vec3(0.48,0.68,0.71) * smoothstep(0.82,0.94,flow) * water * light;
	} else if (road > 0) {
		float wear = 0.77 + n * 0.39;
		rgb = mix(vec3(0.19,0.21,0.25), vec3(0.43,0.46,0.49), n);
		rgb *= 0.86 + 0.28 * grain;
		bool crossing = road == 1;
		float curb = crossing ? min(p.x,3320.0-p.x)-sidewalk_width : p.y + 235.0;
		float center = abs(p.x-1660.0);
		bool paint = crossing ? (curb > 60.0 && abs(p.y) < 284.0 && mod(curb-60.0,266.0) < 151.0)
			: (curb > 16.0 && curb < 44.0);
		// Stop lines for opposing lanes.
		if (crossing && curb > 16.0 && center > 47.0) {
			float stop = p.x < 1660.0 ? -395.0 : 1250.0;
			paint = paint || abs(p.y - stop) < 19.0;
		}
		bool yellow = crossing ? (center > 12.0 && center < 47.0 && abs(p.y) > 314.0)
			: (curb > 78.0 && curb < 102.0);
		if ((paint || yellow) && fleck + grain * 0.21 > 0.21)
			rgb = (yellow ? vec3(1.0,0.71,0.17) : vec3(0.83,0.82,0.78)) * wear;
		if (curb < 0.0) {
			vec2 joint = mod(vec2(curb,p.y),vec2(167.0,184.0));
			rgb = vec3(0.68,0.64,0.57) * wear;
			if (min(joint.x,joint.y) < 3.0) rgb *= 0.57;
			if (curb < -58.0 && curb > -142.0 && abs(p.y) < 284.0) {
				float d = length(mod(p, 21.0) - 10.0);
				rgb = vec3(0.99,0.71,0.19) * wear * (d < 6.0 ? 1.12 : (d < 8.0 ? 0.65 : 0.92));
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
		rgb = forest_side(uv.x);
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
	if (ledge) {
		if (top) {
			// A narrow sunlit lip separates the walkable face from the drop.
			rgb *= 1.07 + 0.21 * (1.0 - smoothstep(0.0, 3.0, edge - uv.y));
		} else {
			float shade = smoothstep(0.0, block_size.y, below);
			rgb *= mix(vec3(0.83, 0.81, 0.80), vec3(0.47, 0.49, 0.55), shade);
			rgb *= 0.74 + 0.26 * smoothstep(0.0, 4.0, below);
		}
	}
	ALBEDO = OUTPUT_IS_SRGB ? rgb : pow(rgb, vec3(2.2));
	ROUGHNESS = 1.0;
}
