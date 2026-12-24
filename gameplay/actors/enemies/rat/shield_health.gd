extends HealthComponent
## Only the raised shield protects the front. Hits from behind still interrupt the bash.

func receive_damage(context: DamageContext) -> bool:
	var rat := get_parent() as ArmedRat
	if context.source is PlayerActor and _blocked(rat, context.source):
		return false
	return super.receive_damage(context)

func _blocked(rat: ArmedRat, attacker: PlayerActor) -> bool:
	var guard := rat if rat.role == ArmedRat.Role.SHIELD else rat.front
	if not is_instance_valid(guard) or guard.role != ArmedRat.Role.SHIELD or guard.health.current_health <= 0.0:
		return false
	var attack := guard.current_state as RatAttackState
	if attack == null or attack.attacked:
		return false
	var origin := Vector2(attacker.global_position.x, attacker.movement.depth)
	if attack.aim.dot((origin - guard.ground_position()).normalized()) < 0.5:
		return false
	if guard == rat:
		return true
	# A wide player hitbox can overlap two ranks. Only cover an ally if
	# the actual line from the attacker crosses the raised shield first.
	var line := rat.ground_position() - origin
	var to_guard := guard.ground_position() - origin
	var along := to_guard.dot(line)
	return rat.in_formation() and along > 0.0 and along < line.length_squared() \
			and absf(line.normalized().cross(to_guard)) <= 16.0
