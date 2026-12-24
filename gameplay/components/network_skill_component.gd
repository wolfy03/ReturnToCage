class_name NetworkSkillComponent
extends Node
## Input boundary for the fixed slot skills (S5, S8), beside [NetworkDodgeComponent].
##
## Offline, the local simulating actor hands a fresh key press to
## GameSession.try_use_skill(), which validates and commits it once (S4).
## In multiplayer the local player's presentation actor (host or client) hands
## it to PlayerSkillReplicationService, which sends a request only once the
## first owner state arrived and the world is ready; the host decides. Remote
## presentation actors and the host's server runtime actors never read keys.
## A remote player's success arrives as skill_presented, presentation only.

## The outcome of a local request, for local feedback (HUD in S6). Emitted for
## refusals too; the gameplay event of a success is GameSession.player_skill_used.
signal skill_request_resolved(result: SkillUseResult)
## Another player's committed use in this world (presentation only, once).
signal skill_presented(skill_id: StringName, sequence: int)

var actor: PlayerActor
var input: PlayerInputComponent

func configure(p_actor: PlayerActor, p_input: PlayerInputComponent) -> void:
	actor = p_actor
	input = p_input
	if not input.skill_requested.is_connected(_on_skill_requested):
		input.skill_requested.connect(_on_skill_requested)
	var service := _service()
	if service != null:
		service.local_request_resolved.connect(_on_service_resolved)
		service.skill_presented.connect(_on_service_presented)

func _exit_tree() -> void:
	if input != null and is_instance_valid(input) and input.skill_requested.is_connected(_on_skill_requested):
		input.skill_requested.disconnect(_on_skill_requested)
	var service := _service()
	if service != null:
		if service.local_request_resolved.is_connected(_on_service_resolved):
			service.local_request_resolved.disconnect(_on_service_resolved)
		if service.skill_presented.is_connected(_on_service_presented):
			service.skill_presented.disconnect(_on_service_presented)

func _service() -> PlayerSkillReplicationService:
	return get_tree().get_first_node_in_group(&"player_skill_replication_service") as PlayerSkillReplicationService \
		if is_inside_tree() else null

## Whether this actor may turn a key press into a request right now.
func accepts_local_requests() -> bool:
	if actor == null or not is_instance_valid(actor) or not actor.is_local_player():
		return false
	if not NetworkManager.is_multiplayer_active():
		return actor.is_simulation_authority()
	var service := _service()
	return service != null and service.can_request()

func _on_skill_requested(key: int) -> void:
	if not is_instance_valid(actor) or not actor.is_local_player():
		return
	var state := actor.player_state()
	if state == null or state != GameSession.get_local_player():
		return
	var entry := state.hotbar.entry_at(key)
	# Items have their own authority and readiness checks, independent of skill sync.
	if entry is ItemDefinition:
		actor.use_quick_consumable(entry.id)
		return
	if not entry is SkillDefinition or not accepts_local_requests():
		return
	var slot: int = entry.slot
	if not NetworkManager.is_multiplayer_active():
		skill_request_resolved.emit(GameSession.try_use_skill(actor, slot))
	else:
		_service().request_use(slot, input.attack_direction(actor.facing))

func _on_service_resolved(result: SkillUseResult) -> void:
	if actor != null and is_instance_valid(actor) and actor.is_local_player():
		skill_request_resolved.emit(result)

func _on_service_presented(peer_id: int, skill_id: StringName, sequence: int) -> void:
	if actor != null and is_instance_valid(actor) and actor.peer_id == peer_id and not actor.is_simulation_authority():
		skill_presented.emit(skill_id, sequence)
