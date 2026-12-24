shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never;

// Only show the portion of the local player's silhouette hidden by nearer
// opaque geometry. Godot 4.8 uses reversed depth in both renderers.
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest;
uniform sampler2D sheet : source_color, filter_nearest;

void fragment() {
	float surface = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	if (surface <= FRAGCOORD.z + 0.0005 || texture(sheet, UV).a < 0.32) {
		discard;
	}
	ALBEDO = vec3(1.0, 0.77, 0.38);
	ALPHA = 0.58;
}
