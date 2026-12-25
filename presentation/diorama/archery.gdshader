shader_type spatial;
render_mode unshaded, cull_disabled;
#include "archery.gdshaderinc"

uniform sampler2D sheet : source_color, filter_nearest;

void fragment() {
	vec4 pixel = pose_pixel(sheet, UV) * COLOR;
	ALBEDO = pixel.rgb;
	ALPHA = pixel.a;
	ALPHA_SCISSOR_THRESHOLD = 0.32;
}
