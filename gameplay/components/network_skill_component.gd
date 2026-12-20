class_name NetworkSkillComponent
extends Node
## Input boundary for the fixed slot skills (S5), beside [NetworkDodgeComponent].
##
## Offline only for now: the local, simulating actor hands a fresh key press to
## GameSession.try_use_skill(), which validates and commits it once (S4).
## Multiplayer hosts, clients and remote presentation actors do not open skill
## input until the S7/S8 request/response path exists, so a press there does
## nothing and sends nothing.

## The outcome of a local request, for local feedback (HUD in S6). Emitted for
## refusals too; the gameplay event of a success is GameSession.player_skill_used.
signal skill_request_resolved(result: SkillUseResult)

var actor: PlayerActor
var input: PlayerInputComponent

func configure(p_actor: PlayerActor, p_input: PlayerInputComponent) -> void:
	actor = p_actor
	input = p_input
	if not input.skill_requested.is_connected(_on_skill_requested):
		input.skill_requested.connect(_on_skill_requested)

func _exit_tree() -> void:
	if input != null and is_instance_valid(input) and input.skill_requested.is_connected(_on_skill_requested):
		input.skill_requested.disconnect(_on_skill_requested)

## Whether this actor may turn a key press into an activation right now.
func accepts_local_requests() -> bool:
	return actor != null and is_instance_valid(actor) and actor.is_local_player() \
		and actor.is_simulation_authority() and not NetworkManager.is_multiplayer_active()

func _on_skill_requested(slot: int) -> void:
	if not accepts_local_requests():
		return
	skill_request_resolved.emit(GameSession.try_use_skill(actor, slot))
