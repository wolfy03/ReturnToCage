extends HealthComponent
## Only the raised shield protects the front. Hits from behind still interrupt the bash.

func receive_damage(context: DamageContext) -> bool:
	var rat := get_parent() as EnemyAgent
	var attack := rat.current_state as RatAttackState
	if attack != null and not attack.attacked and context.source is PlayerActor:
		var player := context.source as PlayerActor
		var offset := Vector2(player.global_position.x, player.movement.depth) - rat.ground_position()
		if attack.aim.dot(offset.normalized()) >= 0.5:
			return false
	return super.receive_damage(context)
