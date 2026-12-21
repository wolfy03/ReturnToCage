class_name UiScale
extends RefCounted
## Scale only interface controls. Inverse anchors keep the edges aligned with
## the viewport and leave world rendering and mouse coordinates unchanged.

static func wrap(layer: CanvasLayer) -> Control:
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return root

static func fit(root: Control, minimum: Vector2 = Vector2.ZERO, reserved_height: float = 0.0) -> void:
	var bounds := root.get_viewport_rect().size
	var factor := LocalSettings.ui_scale / 100.0
	if minimum.x > 0.0:
		factor = minf(factor, bounds.x / minimum.x)
	if minimum.y > 0.0:
		factor = minf(factor, (bounds.y - reserved_height) / minimum.y)
	if factor <= 0.0:
		return
	root.scale = Vector2.ONE * factor
	root.set_anchor(SIDE_RIGHT, 1.0 / factor, true)
	root.set_anchor(SIDE_BOTTOM, 1.0 / factor, true)
