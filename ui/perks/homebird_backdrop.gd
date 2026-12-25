class_name HomebirdBackdrop
extends RefCounted
## Art of the Homebird constellation map (presentation only, outside the content
## scan): a night sky and the outline of a bird flying home, in the same
## normalized coordinates as the stars (0..1 across the map).

const SKY_TOP := Color(0.05, 0.07, 0.16)
const SKY_BOTTOM := Color(0.10, 0.09, 0.22)
const SILHOUETTE := Color(0.62, 0.70, 0.95, 0.16)
const OUTLINE := Color(0.70, 0.78, 1.0, 0.32)

## A bird seen from below, wings spread: tail at the bottom, head at the top.
const BIRD: Array[Vector2] = [
	Vector2(0.50, 0.95), Vector2(0.44, 0.80), Vector2(0.36, 0.66), Vector2(0.20, 0.46), Vector2(0.04, 0.16),
	Vector2(0.20, 0.26), Vector2(0.38, 0.40), Vector2(0.46, 0.22), Vector2(0.50, 0.05), Vector2(0.54, 0.22),
	Vector2(0.62, 0.40), Vector2(0.80, 0.26), Vector2(0.96, 0.16), Vector2(0.80, 0.46), Vector2(0.64, 0.66),
	Vector2(0.56, 0.80),
]

## Faint background stars, fixed so every frame looks the same.
static func sky_points() -> Array[Vector2]:
	var points: Array[Vector2] = []
	var random := RandomNumberGenerator.new()
	random.seed = 7
	for index in 70:
		points.append(Vector2(random.randf(), random.randf()))
	return points

static func draw_sky(canvas: CanvasItem, rect: Rect2) -> void:
	var colors := PackedColorArray([SKY_TOP, SKY_TOP, SKY_BOTTOM, SKY_BOTTOM])
	canvas.draw_polygon(PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end,
		Vector2(rect.position.x, rect.end.y)]), colors)
	for point in sky_points():
		canvas.draw_circle(rect.position + point * rect.size, 1.2, Color(1, 1, 1, 0.35))

static func draw(canvas: CanvasItem, rect: Rect2, to_map: Callable) -> void:
	draw_sky(canvas, rect)
	var outline := PackedVector2Array()
	for point in BIRD:
		outline.append(to_map.call(point))
	# Fill only a polygon that triangulates; the outline is drawn either way.
	if not Geometry2D.triangulate_polygon(outline).is_empty():
		canvas.draw_colored_polygon(outline, SILHOUETTE)
	outline.append(outline[0])
	canvas.draw_polyline(outline, OUTLINE, 2.0, true)
