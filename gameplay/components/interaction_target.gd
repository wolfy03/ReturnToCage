class_name InteractionTarget
extends Area2D

signal activated(actor: Node)

## Translation key of the interaction caption (or text shown as it is).
@export var prompt: String = "PROMPT_INTERACT_DEFAULT"
## Values for the prompt's placeholders. A StringName value is a content or
## resident id and shows as its name; a String that is a translation key is
## translated. Both are resolved when shown, so a language change applies.
var prompt_args: Dictionary = {}
@export var interaction_priority: int = 0
@export var interaction_id: StringName
@export var enabled: bool = true
var gather_depth := NAN
## Half the target's own Z span, in addition to the player's reach.
var depth_half_extent := 0.0

## The caption in the current language.
func display_prompt() -> String:
	if not LocalizationManager.is_key(prompt):
		return prompt
	var values := {}
	for key in prompt_args:
		var value: Variant = prompt_args[key]
		if value is StringName:
			values[key] = ContentText.name_of(value)
		elif value is String and LocalizationManager.is_key(value):
			values[key] = LocalizationManager.text(value)
		else:
			values[key] = value
	return LocalizationManager.text(prompt, values)

func can_interact(actor: Node) -> bool:
	return enabled and (not actor is PlayerActor or within_depth(actor))

func interaction_depth() -> float:
	return gather_depth if is_finite(gather_depth) else GroundSpace.target_z(interaction_id)

func within_depth(actor: PlayerActor) -> bool:
	return absf(actor.movement.depth - interaction_depth()) <= 58.0 + depth_half_extent

## Reuse the authored interaction shapes, independent of broadphase timing.
## Both transforms come from the server world, never from an intent payload.
func is_in_range(actor: PlayerActor) -> bool:
	if actor == null or not within_depth(actor) or not actor.global_position.is_finite() or not global_position.is_finite():
		return false
	for source in actor.interaction.get_children():
		if not source is CollisionShape2D or source.disabled or source.shape == null:
			continue
		for target in get_children():
			if target is CollisionShape2D and not target.disabled and target.shape != null \
					and source.shape.collide(source.global_transform, target.shape, target.global_transform):
				return true
	return false

func interact(actor: Node) -> bool:
	if not can_interact(actor):
		return false
	activated.emit(actor)
	return true
