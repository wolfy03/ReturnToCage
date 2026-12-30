class_name RatArrow
extends "res://gameplay/actors/enemies/enemy_projectile.gd"

const SPEED := 285.0
var _archer: EnemyAgent
var _damage := 0.0

static func launch(archer: EnemyAgent, origin: Vector3, direction: Vector3) -> RatArrow:
	var shot := RatArrow.new()
	shot._archer = archer
	if archer.is_simulation_authority():
		shot._damage = archer.effect_stats.value(&"attack_power")
	# Sweep the nocked arrow's initial length as well.
	shot._start(archer, origin, direction, SPEED, archer.definition.attack_range + 40.0, 30.0)
	shot.add_to_group(&"rat_arrows")
	return shot

func _hit_player(player: PlayerActor) -> void:
	if _damage > 0.0:
		var source := _archer if is_instance_valid(_archer) else null
		player.health.receive_damage(DamageContext.new(_damage, &"physical", source, &"hostile", Vector2(_direction.x * 80, -20)))

func _draw() -> void:
	var angle := Vector2(_direction.x, _direction.y + _direction.z * sin(GroundSpace.PITCH)).angle()
	draw_set_transform(Vector2(0, _point.z * sin(GroundSpace.PITCH)), angle)
	draw_line(Vector2(-42, 0), Vector2.ZERO, Color(1, 0.78, 0.38, 0.33), 2.0, true)
	draw_line(Vector2(-25, 0), Vector2.ZERO, Color("321d17"), 3.0, true)
	draw_line(Vector2(-25, 0), Vector2.ZERO, Color("efbc70"), 1.2, true)
	var head := PackedVector2Array([Vector2(-8, -3), Vector2(2, 0), Vector2(-8, 3), Vector2(-6, 0), Vector2(-8, -3)])
	draw_colored_polygon(head.slice(0, 4), Color("eee7d6"))
	draw_polyline(head, Color("352725"), 0.8, true)
	for side in [-1, 1]:
		draw_line(Vector2(-25, side * 3), Vector2(-18, 0), Color("b84a24"), 2.5, true)
