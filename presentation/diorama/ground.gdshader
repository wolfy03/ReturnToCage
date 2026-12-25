shader_type spatial;
render_mode specular_disabled;

uniform bool path;
uniform vec2 brook_span;
uniform bool stone;
uniform bool bark;
uniform bool forest;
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
	if (stone) {
		vec2 tile = p / vec2(47.0, 29.0);
		tile.x += mod(floor(tile.y), 2.0) * 0.5;
		vec2 seams = fract(tile);
		float wet = smoothstep(0.57, 0.7, broad + 0.15 * fleck);
		rgb = mix(vec3(0.13,0.22,0.25), vec3(0.49,0.55,0.53), n + 0.2 * hash(floor(tile)));
		rgb *= 1.0 - wet * 0.33;
		if (seams.x < 0.026 || seams.y < 0.04) rgb *= 0.48;
		else if (seams.y < 0.08) rgb *= 1.32;
		if (!top && below < 3.0) rgb *= 1.36;
	} else if (bark) {
		float rings = noise(p * vec2(0.033,0.38));
		rgb = mix(vec3(0.2,0.10,0.065), vec3(0.69,0.44,0.21), rings * 0.7 + n * 0.3);
		if (!top) rgb *= 1.05 - smoothstep(0.0, 36.0, below) * 0.55;
	} else {
		vec3 grass = mix(vec3(0.19,0.28,0.10), vec3(0.65,0.69,0.24), n);
		vec3 soil = mix(vec3(0.42,0.24,0.12), vec3(0.93,0.75,0.48), n);
		if (forest) {
			grass *= vec3(0.64,0.91,0.83);
			soil *= vec3(0.88,0.83,0.78);
		}
		if (top) {
			float winding = sin(p.x * 0.016) * 11.0 + (broad - 0.5) * 62.0;
			float rim = abs(p.y + winding) + (fleck - 0.5) * 46.0;
			float verge = path ? smoothstep(68.0, 112.0, rim) : 1.0;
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
			if (edge - uv.y < 2.0) rgb *= 1.25;
		} else {
			rgb = mix(soil * 0.66, grass, step(below, 5.0 + fleck * 7.0));
			rgb *= 1.0 - smoothstep(5.0, 66.0, below) * 0.56;
		}
	}
	ALBEDO = OUTPUT_IS_SRGB ? rgb : pow(rgb, vec3(2.2));
	ROUGHNESS = 1.0;
}
