extends MapLayout
## Minimal dry map with no park content. Only used by tests.

func _init() -> void:
	map_id = &"test_plateau"
	spawn = Vector2(-4, 7)
	half_extent = 20
	play_limit = 16.0
	build_heights()

func _shape(_point: Vector2) -> float:
	return 3.0
