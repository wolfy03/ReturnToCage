class_name SkillService
extends RefCounted
## Host-side activation of the fixed slot skills (S4).
##
## try_use() validates everything first and then commits once: stamina or mana
## is paid, the cooldown starts and the skill takes effect inside one
## StatBlock update so stat listeners run only
## after the whole activation exists. A request made while a commit is running
## is refused as BUSY, and GameSession refuses save/load during it, so no
## listener can store or repeat a half-applied activation.
##
## No UI text, input or RPC here: callers turn the typed result into those.

var _registry: Node
var _session: Node
var _committing: bool = false
## Test seam: Callable(access: SkillAccess) -> void, may change the answer.
var _access_override: Callable

func _init(registry: Node, session: Node) -> void:
	_registry = registry
	_session = session

func is_committing() -> bool:
	return _committing

func set_access_override_for_tests(override: Callable) -> void:
	_access_override = override

## Side-effect free: reads definitions only.
func resolve_access(player_id: StringName, skill_id: StringName) -> SkillAccess:
	var access := SkillAccess.new()
	access.player_id = player_id
	access.skill_id = skill_id
	var skill := _registry.get_definition(skill_id) as SkillDefinition if _registry != null and not skill_id.is_empty() else null
	if skill == null or player_id.is_empty():
		return access
	access.valid = true
	# P5: the definition's default and the player's perks, read the same way by
	# the HUD, the activation check and the actual payment.
	var personal: PersonalProgressionState = _session.progression.get_personal_progression(player_id) \
		if _session != null and _session.progression != null else null
	var perks := PerkEffectResolver.resolve(personal.perks.ranks() if personal != null else {}, _registry)
	access.granted = skill.granted_by_default or perks.unlocked_skills.has(skill_id)
	access.stamina_cost = maxf(0.0, skill.stamina_cost - float(perks.cost_reductions.get(skill_id, 0.0)))
	if _access_override.is_valid():
		_access_override.call(access)
	return access

func try_use(actor: PlayerActor, slot: int, aim := Vector2.ZERO) -> SkillUseResult:
	var skill := _registry.get_skill_by_slot(slot) as SkillDefinition if _registry != null else null
	if skill == null:
		return SkillUseResult.make(SkillUseResult.Code.INVALID_SLOT, slot)
	if _committing:
		return SkillUseResult.make(SkillUseResult.Code.BUSY, slot, skill.id)
	if actor == null or not is_instance_valid(actor) or not actor.is_inside_tree():
		return SkillUseResult.make(SkillUseResult.Code.INVALID_ACTOR, slot, skill.id)
	if not actor.is_simulation_authority():
		return SkillUseResult.make(SkillUseResult.Code.NO_AUTHORITY, slot, skill.id)
	var peer_id := actor.peer_id
	var state: PlayerState = _session.get_player(peer_id)
	var player_id: StringName = _session.get_player_id(peer_id)
	if state == null or player_id.is_empty() or actor.player_state() != state \
			or NetworkManager.authoritative_actor(peer_id) != actor:
		return SkillUseResult.make(SkillUseResult.Code.INVALID_ACTOR, slot, skill.id)
	# Life before session: an offline death also moves the session to RESPAWNING.
	var runtime: PlayerRuntimeState = _session.get_player_runtime(peer_id)
	if runtime == null or runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE \
			or not actor.has_current_life() or actor.is_death_handled():
		return SkillUseResult.make(SkillUseResult.Code.NOT_ALIVE, slot, skill.id)
	var world: PlayerWorldState = _session.get_peer_world(peer_id)
	if world == null or _session.session_id.is_empty() \
			or _session.phase not in [GameSession.Phase.SETTLEMENT, GameSession.Phase.ADVENTURE]:
		return SkillUseResult.make(SkillUseResult.Code.INVALID_SESSION, slot, skill.id)
	# Multiplayer actors always carry their assigned world. Offline setup may
	# leave it empty; then the session world plus the current actor decide.
	if (NetworkManager.is_multiplayer_active() or not actor.world_id.is_empty()) and actor.world_id != world.world_id:
		return SkillUseResult.make(SkillUseResult.Code.INVALID_ACTOR, slot, skill.id)
	if not actor.combat_action.is_idle() or actor.hurt.is_active() or actor.dodge.is_active() \
			or actor.movement.mode == MovementComponent.Mode.CLIMB or actor.return_channel > 0.0 \
			or actor.input_buffer.has_pending():
		return SkillUseResult.make(SkillUseResult.Code.BUSY, slot, skill.id)
	var access := resolve_access(player_id, skill.id)
	if not access.valid:
		return SkillUseResult.make(SkillUseResult.Code.INVALID_CONTENT, slot, skill.id)
	var cost := access.stamina_cost
	if not access.granted:
		return SkillUseResult.make(SkillUseResult.Code.LOCKED, slot, skill.id, cost)
	if state.skills.is_cooling_down(skill.id):
		return SkillUseResult.make(SkillUseResult.Code.COOLDOWN, slot, skill.id, cost)
	if skill.is_spell():
		return _cast_spell(actor, state, skill, aim)
	var effect := _registry.get_definition(skill.effect_id) as EffectDefinition
	if effect == null or not is_finite(cost) or cost < 0.0 \
			or not is_finite(skill.cooldown_seconds) or skill.cooldown_seconds <= 0.0:
		return SkillUseResult.make(SkillUseResult.Code.INVALID_CONTENT, slot, skill.id, cost)
	if not actor.combat.can_spend_stamina(cost):
		return SkillUseResult.make(SkillUseResult.Code.NO_STAMINA, slot, skill.id, cost)

	var source := SkillCooldownSaveCodec.effect_source(skill.id)
	_committing = true
	state.stats.begin_update()
	var paid := actor.combat.spend_stamina(cost)
	var started := paid and state.skills.start(skill.id, skill.cooldown_seconds)
	if started:
		state.effects.apply_effect(effect, ItemDefinition.FoodSlot.NONE, source, false, skill.id)
	elif paid:
		# Unreachable after the checks above; never keep a charge without a use.
		actor.combat.combat_runtime.regenerate(cost)
	state.stats.end_update()
	_committing = false
	if not started:
		push_error("Skill %s passed validation but could not be committed" % skill.id)
		return SkillUseResult.make(SkillUseResult.Code.INVALID_CONTENT, slot, skill.id, cost)
	return SkillUseResult.make(SkillUseResult.Code.OK, slot, skill.id, cost)

func _cast_spell(actor: PlayerActor, state: PlayerState, skill: SkillDefinition, aim: Vector2) -> SkillUseResult:
	if not skill.validate_definition(_registry).is_empty():
		return SkillUseResult.make(SkillUseResult.Code.INVALID_CONTENT, skill.slot, skill.id)
	if skill.slot == SkillDefinition.HEAL_SLOT:
		if actor.health.current_health <= 0.0 or state.health <= 0.0:
			return SkillUseResult.make(SkillUseResult.Code.NOT_ALIVE, skill.slot, skill.id)
		if actor.health.current_health >= actor.health.max_health:
			return SkillUseResult.make(SkillUseResult.Code.HEALTH_FULL, skill.slot, skill.id)
	if state.mana < skill.mana_cost:
		return SkillUseResult.make(SkillUseResult.Code.NO_MANA, skill.slot, skill.id)
	_committing = true
	state.stats.begin_update()
	var previous := state.mana
	state.stats.set_base(&"mana", previous - skill.mana_cost)
	var started := state.skills.start(skill.id, skill.cooldown_seconds)
	if started:
		if skill.slot == SkillDefinition.HEAL_SLOT:
			actor.health.heal(skill.heal_amount)
			if actor.presentation_enabled:
				HealBurst.play(actor)
		else:
			if aim.is_zero_approx():
				aim = actor.input.attack_direction(actor.facing)
			Fireball.launch(actor, skill, actor.global_position, actor.movement.depth, aim, true)
	else:
		state.stats.set_base(&"mana", previous)
	state.stats.end_update()
	_committing = false
	return SkillUseResult.make(SkillUseResult.Code.OK if started else SkillUseResult.Code.INVALID_CONTENT, skill.slot, skill.id)
