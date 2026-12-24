class_name ServerCombatService
extends RefCounted

## Hands a validated intent to the actor's authoritative input buffer, which
## decides whether it runs now, waits for an authored window, or is refused.
## Network authentication and life-state checks deliberately stay in the network
## components; gameplay scheduling deliberately stays in the buffer.
static func submit_player_attack(actor: PlayerActor, sequence: int, aim := Vector2.ZERO) -> CombatInputBufferComponent.SubmitResult:
	if actor == null or not is_instance_valid(actor) or actor.input_buffer == null:
		return CombatInputBufferComponent.SubmitResult.REJECTED
	if aim.is_zero_approx():
		aim = actor.input.attack_direction(actor.facing)
	if not GroundSpace.valid_aim(aim):
		return CombatInputBufferComponent.SubmitResult.REJECTED
	var facing := actor.facing if is_zero_approx(aim.x) else signf(aim.x)
	return actor.input_buffer.submit_attack(sequence, facing, aim)

static func submit_player_dodge(
	actor: PlayerActor, sequence: int, direction: float
) -> CombatInputBufferComponent.SubmitResult:
	if actor == null or not is_instance_valid(actor) or actor.input_buffer == null:
		return CombatInputBufferComponent.SubmitResult.REJECTED
	return actor.input_buffer.submit_dodge(sequence, direction)
