class_name ProjectileAttackStrategy
extends AttackStrategy

func execute(
	weapon: WeaponDefinition,
	attack: AttackDefinition,
	context: DamageContext,
	actor: CharacterBody2D,
	_hitbox: HitboxComponent,
	facing: float
) -> bool:
	if weapon == null or weapon.attack_scene == null or attack == null:
		return false
	var instance: Node = weapon.attack_scene.instantiate()
	if not instance is ProjectileAttack:
		instance.free()
		return false
	# Commit only after the scene passed validation, before any hit can resolve.
	if not weapon.ammo_item_id.is_empty():
		if not actor is PlayerActor or not actor.is_simulation_authority() \
				or actor.player_state().inventory.remove_item(weapon.ammo_item_id, 1).changed != 1:
			instance.free()
			return false
	actor.get_parent().add_child(instance)
	instance.global_position = actor.global_position
	instance.launch(attack, context, facing)
	return true
