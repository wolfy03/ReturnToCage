extends Node

var failures := 0
var checks := 0

func _ready() -> void:
	preload("res://tests/unit/test_grooming.gd").new().run(self)
	preload("res://tests/unit/test_map_layout.gd").new().run(self)
	preload("res://tests/unit/test_park3d.gd").new().run(self)
	print("PARK UNIT %s (%d checks, %d failed)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	get_tree().quit(0 if failures == 0 else 1)

func assert_true(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func assert_equal(actual: Variant, expected: Variant, message: String) -> void:
	assert_true(actual == expected, "%s (expected %s, got %s)" % [message, expected, actual])
