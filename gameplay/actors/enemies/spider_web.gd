extends "res://gameplay/actors/enemies/enemy_projectile.gd"

const SLOW := preload("res://data/content/effects/webbed.tres")
const THREAD := Color("d5f8ff")

func launch(spider: EnemyAgent, origin: Vector3, direction: Vector3) -> void:
	_start(spider, origin, direction, 220.0, spider.definition.chase_range + 32.0)
	add_to_group(&"spider_webs")

func _hit_player(player: PlayerActor) -> void:
	var health := player.health
	if health.god_mode or health.evasion_invulnerable or health.invulnerable_remaining > 0.0:
		return
	player.effects.apply_effect(SLOW)

func _draw() -> void:
	var heading := Vector2(_direction.x, _direction.y + _direction.z * sin(GroundSpace.PITCH))
	draw_set_transform(Vector2(0, _point.z * sin(GroundSpace.PITCH)), heading.angle())
	draw_line(Vector2(-25, 0), Vector2.ZERO, Color(0.7, 0.95, 1, 0.6), 2.0, true)
	draw_circle(Vector2.ZERO, 10, Color(0.05, 0.22, 0.32, 0.65))
	for i in 8:
		var spoke := Vector2.RIGHT.rotated(i * TAU / 8)
		draw_line(Vector2.ZERO, spoke * 11, THREAD, 1.1, true)
		for radius in [5, 9]:
			draw_line(spoke * radius, spoke.rotated(TAU / 8) * radius, THREAD, 1.1, true)
	draw_circle(Vector2.ZERO, 2.5, Color.WHITE)
