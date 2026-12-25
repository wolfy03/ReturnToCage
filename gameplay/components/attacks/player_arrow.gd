class_name PlayerArrow
extends ProjectileAttack
## A swept tip instead of area_entered, so a shot stops at the first wall
## or hostile, including the short segment between the actor and the bow.

const TEXTURE_PATH := "res://assets/weapons/arrow.svg"
# The projected heading drives the artwork. Travel and range use XYZ.
var flight := Vector2.RIGHT
var trajectory := Vector3.RIGHT
var _sprite: Sprite2D
var _shooter: PlayerActor
var _preferred_id := 0
var _query := PhysicsShapeQueryParameters2D.new()

## Local feedback and authoritative draw use the same projected hurtboxes.
## A client only previews its local replicas. No chosen ID is sent to the host.
static func target_under_cursor(actor: PlayerActor, cursor: Vector2) -> EnemyAgent:
	if cursor == Vector2.ZERO or not cursor.is_finite():
		return null
	var selected: EnemyAgent
	var authority := actor.is_simulation_authority()
	var pitch := sin(GroundSpace.PITCH)
	var start := actor.movement.depth
	var best := INF
	for node in actor.get_tree().get_nodes_in_group(&"enemy"):
		var enemy := node as EnemyAgent
		if enemy == null or enemy.world_id != actor.world_id or enemy.get_world_2d() != actor.get_world_2d() \
				or enemy.is_queued_for_deletion() or enemy.is_simulation_authority() != authority \
				or enemy.health.current_health <= 0 or enemy.hurtbox.faction != &"hostile":
			continue
		var collision := enemy.hurtbox.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if collision == null or collision.disabled or collision.shape == null:
			continue
		var point := actor.global_position + cursor - Vector2.DOWN * (enemy.depth - start) * pitch
		var local := collision.to_local(point)
		var bounds := collision.shape.get_rect()
		if not bounds.grow(1.0).has_point(local):
			continue
		var score := local.distance_squared_to(bounds.get_center())
		if selected == null or score < best or (score == best and (enemy.depth > selected.depth \
				or (enemy.depth == selected.depth and enemy.network_entity_id < selected.network_entity_id))):
			best = score
			selected = enemy
	return selected

## Resolve the missing coordinate once on the authority. Empty ground
## is aimed at shaft height, with excess vertical aim beyond the lane
## boundaries used for elevation. A projected hurtbox disambiguates
## monsters above or below that plane without steering after release.
static func aim_direction(actor: PlayerActor, attack: AttackDefinition, cursor: Vector2, facing: float, angle: float, selected: EnemyAgent) -> Vector3:
	var projected := Vector2.from_angle(angle) * Vector2(facing, 1)
	var pitch := sin(GroundSpace.PITCH)
	var start := actor.movement.depth
	var depth := clampf(start + (cursor.y - attack.hitbox_offset.y) / pitch, GroundSpace.BACK, GroundSpace.FRONT)
	if selected != null:
		depth = selected.depth
	var pivot := attack.projectile_pivot * Vector2(facing, 1)
	var along := (cursor - pivot).dot(projected)
	if along <= 0.001:
		return Vector3(projected.x, projected.y, 0.0)
	var dz := depth - start
	return Vector3(projected.x * along, projected.y * along - dz * pitch, dz).normalized()

func projected_position() -> Vector2:
	return global_position + Vector2.DOWN * _attack_depth * sin(GroundSpace.PITCH)

func launch(attack: AttackDefinition, damage: DamageContext, facing: float) -> void:
	var actor := damage.source as PlayerActor
	if actor == null or not actor.is_simulation_authority():
		queue_free()
		return
	context = damage
	_preferred_id = actor.combat.current_bow_target_id()
	present(actor, attack, Vector3(global_position.x, global_position.y, actor.movement.depth), facing, actor.combat.current_bow_direction())

func present(actor: PlayerActor, attack: AttackDefinition, origin: Vector3, facing: float, heading: Vector3) -> void:
	_shooter = actor
	direction = facing
	var mirror := Vector2(facing, 1.0)
	trajectory = heading
	var projected := Vector2(heading.x, heading.y + heading.z * sin(GroundSpace.PITCH))
	flight = projected.normalized()
	var angle := (flight * mirror).angle()
	_attack_depth = origin.z
	distance_remaining = attack.range
	var shaft := attack.hitbox_offset - attack.projectile_pivot
	var tail := attack.projectile_pivot + Vector2(0, shaft.y).rotated(angle)
	global_position = Vector2(origin.x, origin.y) + tail * mirror
	var shape := RectangleShape2D.new()
	shape.size = attack.hitbox_size
	_query.shape = shape
	_query.collision_mask = 1 | 2
	_query.collide_with_areas = true
	if actor.presentation_enabled:
		_sprite = Sprite2D.new()
		_sprite.texture = load(TEXTURE_PATH)
		_sprite.scale = Vector2.ONE * 0.35
		_sprite.rotation = flight.angle()
		_sprite.offset.x = -_sprite.texture.get_width() * 0.5
		_sprite.z_index = 8
		add_child(_sprite)
	# The nocked length is authored in projected pixels. Sweep its entire
	# physical length too, including depth when shooting straight forward.
	_travel(shaft.x / projected.length())

func _physics_process(delta: float) -> void:
	if is_queued_for_deletion():
		return
	if not is_instance_valid(_shooter) or not _shooter.is_inside_tree() or _shooter.is_queued_for_deletion() \
			or (context != null and (not _shooter.has_current_life() or not _shooter.is_simulation_authority())):
		queue_free()
		return
	_travel(speed * delta)

func _travel(length: float) -> void:
	var travel := minf(length, distance_remaining)
	while travel > 0.0:
		var step := minf(travel, 5.0)
		global_position += Vector2(trajectory.x, trajectory.y) * step
		_attack_depth += trajectory.z * step
		travel -= step
		distance_remaining -= step
		if _impact():
			queue_free()
			return
	if _sprite != null:
		_sprite.position.y = _attack_depth * sin(GroundSpace.PITCH)
	if distance_remaining <= 0.001:
		queue_free()

func _impact() -> bool:
	_query.transform = Transform2D(Vector2(trajectory.x, trajectory.y).angle(), global_position)
	var target: HurtboxComponent
	var preferred: HurtboxComponent
	for hit in get_world_2d().direct_space_state.intersect_shape(_query):
		var body: Object = hit.collider
		if body is FieldPlatform and not body.supports_depth(_attack_depth):
			continue
		if body is StaticBody2D or body is TileMapLayer:
			return true
		if body is HurtboxComponent and body.faction == &"hostile" and body.health != null and body.health.current_health > 0.0:
			var enemy := body.get_parent() as EnemyAgent
			if enemy != null and (enemy.world_id != _shooter.world_id or absf(enemy.depth - _attack_depth) > GroundSpace.MELEE_REACH):
				continue
			# Break ties only for simultaneous hits. An earlier obstruction
			# still stops the shot, and the trajectory never follows a target.
			if enemy != null and enemy.get_instance_id() == _preferred_id:
				preferred = body
			if target == null or (body.global_position - target.global_position).dot(flight) < 0.0:
				target = body
	if preferred != null:
		target = preferred
	if target == null:
		return false
	if context != null:
		target.receive_hit(context)
	return true
