class_name Fireball
extends Node2D
## A short, straight flight in the caster's world. Only the simulation actor
## can deal a hit. Host and remote presentation worlds draw their own copy.

const RADIUS := 10.0
const BURST_SECONDS := 0.19
var _caster: PlayerActor
var _skill: SkillDefinition
var _direction: Vector2
var _depth: float
var _launch_projection: float
var _remaining: float
var _authoritative: bool
var _query := PhysicsShapeQueryParameters2D.new()
var _age := 0.0
var _burst := -1.0

static func launch(actor: PlayerActor, skill: SkillDefinition, origin: Vector2, depth: float, aim: Vector2, authoritative: bool) -> Fireball:
	var shot := Fireball.new()
	shot._caster = actor
	shot._depth = depth
	shot._skill = skill
	shot._direction = aim
	shot._launch_projection = Vector2(origin.x, depth).dot(aim)
	shot._remaining = skill.projectile_range
	shot._authoritative = authoritative and actor.is_simulation_authority()
	shot.visible = actor.presentation_enabled
	shot.z_index = 8
	var circle := CircleShape2D.new()
	circle.radius = RADIUS
	shot._query.shape = circle
	shot._query.collision_mask = 1 | 2 # World geometry and hurtboxes
	shot._query.collide_with_areas = true
	actor.get_parent().add_child(shot)
	shot.global_position = origin
	shot.add_to_group(&"fireballs")
	return shot

func _physics_process(delta: float) -> void:
	if _burst >= 0.0:
		_burst += delta
		if _burst >= BURST_SECONDS:
			queue_free()
		queue_redraw()
		return
	if not is_instance_valid(_caster) or not _caster.is_inside_tree() or _caster.is_queued_for_deletion() \
			or (_authoritative and (not _caster.has_current_life() or not _caster.is_simulation_authority())):
		queue_free()
		return
	_age += delta
	# Sample overlapping circles along the step, including the end of range.
	# Even a long physics frame cannot skip a thin wall or a nearby enemy.
	var travel := minf(_remaining, _skill.projectile_speed * delta)
	while travel > 0.0:
		var step := minf(travel, RADIUS * 0.5)
		global_position.x += _direction.x * step
		_depth += _direction.y * step
		travel -= step
		_remaining -= step
		if _impact():
			_burst = 0.0
			break
	if _remaining <= 0.001 and _burst < 0.0:
		queue_free()
	queue_redraw()

func _impact() -> bool:
	_query.transform = Transform2D(0.0, global_position)
	var target: HurtboxComponent
	for hit in get_world_2d().direct_space_state.intersect_shape(_query):
		var body: Object = hit.collider
		if body is FieldPlatform and body.size.x >= body.size.y and not GroundSpace.is_ground(body.size) \
				and not GroundSpace.on_ledge(_depth):
			continue
		if body is StaticBody2D or body is TileMapLayer:
			return true
		if body is HurtboxComponent and body.faction == &"hostile" and body.health != null and body.health.current_health > 0.0:
			var enemy := body.get_parent() as EnemyAgent
			if _along_path(body) < _launch_projection or absf(_depth - (enemy.depth if enemy != null else 0.0)) > GroundSpace.MELEE_REACH:
				continue
			if target == null or _along_path(body) < _along_path(target):
				target = body
	if target == null:
		return false
	if _authoritative:
		var damage := DamageContext.new(_skill.projectile_damage, &"fire", _caster, &"player")
		damage.target_factions = [&"hostile"]
		target.receive_hit(damage)
	return true

func _along_path(hurtbox: HurtboxComponent) -> float:
	var enemy := hurtbox.get_parent() as EnemyAgent
	return Vector2(hurtbox.global_position.x, enemy.depth if enemy != null else 0.0).dot(_direction)

func _draw() -> void:
	var fade := 1.0 - maxf(0.0, _burst) / BURST_SECONDS
	var projected := Vector2(_direction.x, _direction.y * sin(GroundSpace.PITCH))
	draw_set_transform(Vector2.DOWN * _depth * sin(GroundSpace.PITCH), projected.angle(), Vector2.ONE)
	if _burst >= 0.0:
		var radius := 12.0 + 32.0 * (1.0 - fade)
		draw_circle(Vector2.ZERO, radius, Color(1, 0.36, 0.04, 0.35 * fade))
		draw_arc(Vector2.ZERO, radius, 0, TAU, 32, Color(1, 0.86, 0.33, fade), 3.0)
		for i in 12:
			var ray := Vector2.from_angle(i * TAU / 12.0) * radius * (1.0 + 0.25 * sin(i * 17.0))
			draw_line(ray * 0.5, ray * 1.35, Color(1, 0.76, 0.2, fade), 4.0 * fade)
		return
	var wave := sin(_age * 30.0)
	var tail := minf(1.0, _age * 12.0)
	for i in 6:
		draw_circle(Vector2.ZERO, 32.0 - i * 3.0, Color(1, 0.31, 0.02, 0.07))
	for i in 9:
		var t := fmod(_age * 4.0 + i / 9.0, 1.0)
		draw_circle(Vector2(-t * 78.0 * tail, sin(i * 23.0 + t * 4.0) * 14.0 - t * 7.0), 2.6 * (1.0 - t), Color("ffcf49"))
	for i in 3:
		var size := 14.0 - i * 3.0
		var color: Color = [Color("f34213"), Color("ff9321"), Color("ffe664")][i]
		var length := (56.0 - i * 14.0 + wave * 6.0) * tail
		if length > 0.0:
			draw_colored_polygon(PackedVector2Array([Vector2(0, -size), Vector2(-length, -8.0 + wave * 5.0),
				Vector2(-length * 0.45, 2.0), Vector2(-length * 0.8, 8.0), Vector2(0, size)]), color)
		draw_circle(Vector2.ZERO, size, color)
	draw_circle(Vector2(2, 0), 5.5, Color("fffde7"))
