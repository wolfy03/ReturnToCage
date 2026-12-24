class_name HitboxComponent
extends Area2D
## The collision half of an attack: whether it is live right now, and which
## targets it already hit.
##
## It owns no duration. [CombatComponent] is the single owner of attack phase
## timing and switches this on when the attack enters ATTACK_ACTIVE and off when
## it leaves — nothing here reads `active_seconds` or counts down.

## Defensive technical ceiling for one immediate physics query. This is not a
## gameplay maximum-target rule; `_hit_targets` still defines per-window hits.
const IMMEDIATE_SWEEP_MAX_RESULTS := 256

var context: DamageContext
var active: bool = false
var _attack_depth := 0.0
var _aim := Vector2.RIGHT
var _reach := Vector2.ZERO
var _hit_targets: Array[int] = []

func _ready() -> void:
	area_entered.connect(_on_area_entered)

func _physics_process(_delta: float) -> void:
	# A target can enter the swing along Z without entering the XY area again.
	if active:
		_sweep_overlaps_now()

func configure_geometry(size: Vector2, offset: Vector2, facing: float, aim := Vector2.ZERO) -> bool:
	var collision := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collision == null or not is_finite(size.x) or not is_finite(size.y) \
			or size.x <= 0.0 or size.y <= 0.0 \
			or not is_finite(offset.x) or not is_finite(offset.y):
		return false
	_aim = Vector2(-1.0 if facing < 0.0 else 1.0, 0.0) if aim.is_zero_approx() else aim
	_reach = Vector2(offset.x - size.x * 0.5, offset.x + size.x * 0.5)
	# Project the swept X/Z footprint onto the physics plane. Preserve the
	# authored vertical span so attacking toward the back never aims upward.
	var shape := RectangleShape2D.new()
	shape.size = Vector2(size.x * absf(_aim.x) + 2.0 * GroundSpace.MELEE_REACH * absf(_aim.y), size.y)
	collision.shape = shape
	position = Vector2(offset.x * _aim.x, offset.y)
	return true

## Makes the hitbox live for whatever targets it overlaps, until [method
## deactivate]. Enabling `monitoring` only takes effect on the next physics step,
## so anything already inside the shape is resolved immediately with a direct
## space query — otherwise an attack whose whole ACTIVE phase falls inside one
## long frame would never get a chance to hit.
func activate(p_context: DamageContext) -> void:
	context = p_context
	_attack_depth = context.source.movement.depth if context != null and context.source is PlayerActor else 0.0
	active = true
	_hit_targets.clear()
	set_deferred("monitoring", true)
	_sweep_overlaps_now()

## Ends the live window. `active` drops immediately so that a deferred
## `monitoring` change still in flight cannot deal damage in between.
func deactivate() -> void:
	active = false
	context = null
	_hit_targets.clear()
	set_deferred("monitoring", false)

## Resolves everything currently inside the hitbox shape without waiting for the
## next physics step.
func _sweep_overlaps_now() -> void:
	var collision := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collision == null or collision.shape == null or not is_inside_tree():
		return
	var space := get_world_2d().direct_space_state
	if space == null:
		return
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = collision.shape
	query.transform = collision.global_transform
	query.collision_mask = collision_mask
	query.collide_with_areas = true
	query.collide_with_bodies = false
	for hit in space.intersect_shape(query, IMMEDIATE_SWEEP_MAX_RESULTS):
		_on_area_entered(hit.get("collider") as Area2D)

func _on_area_entered(area: Area2D) -> void:
	if active and area is HurtboxComponent and not _hit_targets.has(area.get_instance_id()):
		var enemy := area.get_parent() as EnemyAgent
		if enemy != null and not _in_ground_range(enemy):
			return
		if area.receive_hit(context):
			_hit_targets.append(area.get_instance_id())

func _in_ground_range(enemy: EnemyAgent) -> bool:
	var actor := get_parent() as PlayerActor
	if actor == null:
		return absf(_attack_depth - enemy.depth) <= GroundSpace.MELEE_REACH
	var offset := enemy.ground_position() - Vector2(actor.global_position.x, actor.movement.depth)
	var forward := offset.dot(_aim)
	# Allow contact with the edge of the hurtbox, never a target behind us.
	const TARGET_RADIUS := 18.0
	return forward >= maxf(0.0, _reach.x - TARGET_RADIUS) and forward <= _reach.y + TARGET_RADIUS \
		and absf(offset.cross(_aim)) <= GroundSpace.MELEE_REACH
