shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never;

#include "archery.gdshaderinc"

// Occluded silhouettes and the local archer's target share a single overlay.
// Godot 4.8 uses reversed depth in both renderers.
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest;
uniform vec4 tint;
uniform sampler2D sheet : source_color, filter_nearest;

uniform bool targeted = false;
uniform vec4 frame_uv = vec4(0.0, 0.0, 1.0, 1.0);

float mask_at(vec2 uv) {
	// Never sample a neighboring animation frame.
	if (any(lessThan(uv, frame_uv.xy)) || any(greaterThanEqual(uv, frame_uv.zw))) {
		return 0.0;
	}
	return step(0.32, textureLod(sheet, uv, 0.0).a);
}

void fragment() {
	float surface = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	bool hidden = surface > FRAGCOORD.z + 0.0005;
	if (targeted) {
		// Outline the current pose even through another monster. Measure
		// the stroke in screen pixels, independent of sprite scale and flip.
		vec2 pixel = fwidth(UV);
		float center = mask_at(UV);
		float edge = 0.0;
		for (int i = 0; i < 8; i++) {
			float a = float(i) * 0.78539816;
			vec2 dir = vec2(cos(a), sin(a)) * pixel;
			if (center > 0.0) {
				edge = max(edge, 1.0 - mask_at(UV + 0.75 * dir));
			} else {
				edge = max(edge, mask_at(UV + 1.8 * dir));
				edge = max(edge, 0.5 * mask_at(UV + 3.0 * dir));
			}
		}
		if (edge > 0.0) {
			ALBEDO = edge > 0.5 ? vec3(1.0, 0.74, 0.07) : vec3(0.06, 0.023, 0.012);
			ALPHA = 1.0;
		} else if (hidden && center > 0.0) {
			ALBEDO = vec3(1.0, 0.54, 0.04);
			ALPHA = 0.35;
		} else {
			discard;
		}
	} else {
		if (!hidden || pose_pixel(sheet, UV).a < 0.32) {
			discard;
		}
		ALBEDO = tint.rgb;
		ALPHA = tint.a;
	}
}
