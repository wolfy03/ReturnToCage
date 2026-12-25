class_name PlayerArrow
extends ProjectileAttack
## A swept tip instead of area_entered, so a shot stops at the first wall
## or hostile, including the short segment between the actor and the bow.

const TEXTURE_PATH := "res://assets/weapons/arrow.svg"
var flight := Vector2.RIGHT
var _shooter: PlayerActor
var _query := PhysicsShapeQueryParameters2D.new()

func launch(attack: AttackDefinition, damage: DamageContext, facing: float) -> void:
	var actor := damage.source as PlayerActor
	if actor == null or not actor.is_simulation_authority():
		queue_free()
		return
	context = damage
	present(actor, attack, Vector3(global_position.x, global_position.y, actor.movement.depth), facing, actor.combat.current_bow_angle())

func present(actor: PlayerActor, attack: AttackDefinition, origin: Vector3, facing: float, angle: float) -> void:
	_shooter = actor
	direction = facing
	var mirror := Vector2(facing, 1.0)
	flight = Vector2.from_angle(angle) * mirror
	_attack_depth = origin.z
	distance_remaining = attack.range
	global_position = Vector2(origin.x, origin.y + attack.hitbox_offset.y)
	var shape := RectangleShape2D.new()
	shape.size = attack.hitbox_size
	_query.shape = shape
	_query.collision_mask = 1 | 2
	_query.collide_with_areas = true
	if actor.presentation_enabled:
		var sprite := Sprite2D.new()
		sprite.texture = load(TEXTURE_PATH)
		sprite.scale = Vector2.ONE * 0.35
		sprite.rotation = flight.angle()
		sprite.offset.x = -sprite.texture.get_width() * 0.5
		sprite.position.y = _attack_depth * sin(GroundSpace.PITCH)
		sprite.z_index = 8
		add_child(sprite)
	# Sweep from the torso to the tip, then follow the rotated shaft.
	var tip := attack.projectile_pivot + (attack.hitbox_offset - attack.projectile_pivot).rotated(angle)
	var lead := tip * mirror - Vector2(0.0, attack.hitbox_offset.y)
	_travel(lead.length(), lead.normalized())

func _physics_process(delta: float) -> void:
	if is_queued_for_deletion():
		return
	if not is_instance_valid(_shooter) or not _shooter.is_inside_tree() or _shooter.is_queued_for_deletion() \
			or (context != null and (not _shooter.has_current_life() or not _shooter.is_simulation_authority())):
		queue_free()
		return
	_travel(speed * delta, flight)

func _travel(length: float, heading: Vector2) -> void:
	var travel := minf(length, distance_remaining)
	while travel > 0.0:
		var step := minf(travel, 5.0)
		global_position += heading * step
		travel -= step
		distance_remaining -= step
		if _impact():
			queue_free()
			return
	if distance_remaining <= 0.001:
		queue_free()

func _impact() -> bool:
	_query.transform = Transform2D(flight.angle(), global_position)
	var target: HurtboxComponent
	for hit in get_world_2d().direct_space_state.intersect_shape(_query):
		var body: Object = hit.collider
		if body is FieldPlatform and not body.supports_depth(_attack_depth):
			continue
		if body is StaticBody2D or body is TileMapLayer:
			return true
		if body is HurtboxComponent and body.faction == &"hostile" and body.health != null and body.health.current_health > 0.0:
			var enemy := body.get_parent() as EnemyAgent
			if enemy != null and absf(enemy.depth - _attack_depth) > GroundSpace.MELEE_REACH:
				continue
			if target == null or (body.global_position - target.global_position).dot(flight) < 0.0:
				target = body
	if target == null:
		return false
	if context != null:
		target.receive_hit(context)
	return true
