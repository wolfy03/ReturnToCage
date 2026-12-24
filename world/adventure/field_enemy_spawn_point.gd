@tool
class_name FieldEnemySpawnPoint
extends Marker2D

@export var spawn_id: StringName
@export var enemy_id: StringName
@export var enabled: bool = true
@export_range(GroundSpace.BACK, GroundSpace.FRONT, 1, "suffix:px") var depth := 0.0
