class_name PlayerAttackCommand
extends RefCounted

var sequence: int
var target: Vector2

func _init(p_sequence: int = -1, p_target: Vector2 = Vector2.ZERO) -> void:
	sequence = p_sequence
	target = p_target

func valid_target() -> bool:
	return target.is_finite() and target.length_squared() <= 100000.0 * 100000.0

func is_valid_after(previous_sequence: int) -> bool:
	return sequence >= 0 and sequence > previous_sequence
