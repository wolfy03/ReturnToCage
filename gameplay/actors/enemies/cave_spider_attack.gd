extends "res://gameplay/actors/enemies/attack_state.gd"
## Commit to the initial target and lane. GroundSpace resolves the rush against terrain.
@export_range(0.01, 1.0, 0.01) var lunge_seconds: float = 0.15
@export var bite_reach: float = 42.0

const Web := preload("res://gameplay/actors/enemies/spider_web.gd")
const WEB_MIN_RANGE := 90.0
const WEB_COOLDOWN := 4.0
var web_cooldown: SceneTreeTimer
var web_direction := Vector3.ZERO
var victim: PlayerActor
var rush_velocity: Vector2

func setup(p_agent: EnemyAgent) -> void:
	super.setup(p_agent)
	if not agent.is_simulation_authority() and agent.presentation_enabled:
		NetworkManager.enemy_projectile_received.connect(_on_web)

func can_shoot_web() -> bool:
	var distance := agent.distance_to_player()
	return distance >= WEB_MIN_RANGE and distance <= agent.definition.chase_range \
		and (web_cooldown == null or web_cooldown.time_left <= 0.0) \
		and absf(agent.global_position.y - agent.player.global_position.y) <= 40.0

func _origin() -> Vector3:
	return Vector3(agent.global_position.x, agent.global_position.y - 5.0, agent.depth)

func _on_web(world: StringName, entity_id: int, origin: Vector3, direction: Vector3) -> void:
	if world == agent.world_id and entity_id == agent.network_entity_id:
		Web.new().launch(agent, origin, direction)

func enter() -> void:
	super.enter()
	web_direction = Vector3.ZERO
	victim = agent.player
	rush_velocity = Vector2.ZERO
	if not is_instance_valid(victim):
		return
	var dx := victim.global_position.x - agent.global_position.x
	if not is_zero_approx(dx):
		agent.facing = signf(dx)
	if can_shoot_web():
		var target := Vector3(victim.global_position.x, victim.global_position.y, victim.movement.depth)
		web_direction = _origin().direction_to(target)
		return
	var travel := maxf(0.0, absf(dx) - bite_reach * 0.75)
	rush_velocity = Vector2(agent.facing * travel, victim.movement.depth - agent.depth) / lunge_seconds

func physics_tick(delta: float) -> StringName:
	if not attacked and remaining <= recovery_seconds + lunge_seconds:
		agent.set_ground_velocity(rush_velocity)
	return super.physics_tick(delta)

func strike() -> void:
	agent.set_ground_velocity(Vector2.ZERO)
	if not is_instance_valid(victim) or agent.player != victim:
		return
	if not web_direction.is_zero_approx():
		var origin := _origin()
		Web.new().launch(agent, origin, web_direction)
		web_cooldown = get_tree().create_timer(WEB_COOLDOWN, false, true)
		if NetworkManager.is_server():
			NetworkManager.broadcast_enemy_projectile(agent.world_id, agent.network_entity_id, origin, web_direction)
		return
	var offset := agent.target_position() - agent.ground_position()
	if offset.x * agent.facing < 0.0 or absf(offset.y) > 18.0:
		return
	if agent.distance_to_player() <= bite_reach:
		agent.perform_attack(Vector2(120, -35))
