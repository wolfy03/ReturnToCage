extends EnemyAgent

## Stacked branches can put a player on another level closer than the
## one standing on this branch. Filter before choosing a target.
func _valid_target(candidate: Variant) -> bool:
	return super._valid_target(candidate) \
			and absf(candidate.global_position.y - global_position.y) <= 20.0 \
			and absf(candidate.movement.depth - depth) <= GroundSpace.MELEE_REACH
