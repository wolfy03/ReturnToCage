class_name ProjectileAttack
extends HitboxComponent

@export var speed: float = 360.0
var direction := Vector2.RIGHT
var distance_remaining: float = 0.0
var _origin := Vector2.ZERO

## A projectile is live for its whole flight and frees itself when the travel
## distance runs out, so it needs no window from the attack timeline.
## Takes the executing [AttackDefinition] rather than the weapon: travel distance
## belongs to the step that fired, and a weapon may fire several different ones.
func launch(attack: AttackDefinition, damage: DamageContext, facing: float) -> void:
	direction = damage.aim if not damage.aim.is_zero_approx() else Vector2(signf(facing), 0.0)
	distance_remaining = attack.range
	var depth := 0.0
	if damage.source is PlayerActor:
		depth = damage.source.movement.depth
	_origin = Vector2(global_position.x, depth)
	activate(damage)

func _in_ground_range(enemy: EnemyAgent) -> bool:
	return (enemy.ground_position() - _origin).dot(direction) >= 0 and super._in_ground_range(enemy)

func _physics_process(delta: float) -> void:
	var distance: float = minf(speed * delta, distance_remaining)
	distance_remaining -= distance
	while distance > 0.0:
		var step := minf(5.0, distance)
		position.x += direction.x * step
		_attack_depth += direction.y * step
		distance -= step
		_sweep_overlaps_now()
	if distance_remaining <= 0.0:
		queue_free()
