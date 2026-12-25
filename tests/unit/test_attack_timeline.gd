extends RefCounted
## Attack timing: AttackDefinition supplies startup/active/recovery, and the
## attack commits exactly once, on entering ATTACK_ACTIVE. CombatComponent is the
## only owner of phase duration — the hitbox has no timer of its own and is live
## only while the attack is in ACTIVE. No phase duration is hard-coded anywhere
## and there is no separate weapon cooldown.

func run(t: Node) -> void:
	_test_definition_validation(t)
	_test_weapon_validation(t)
	await _test_phase_durations_and_commit(t)
	await _test_large_delta(t)
	await _test_hitbox_lifecycle_and_abort(t)
	await _test_depth_entry(t)
	await _test_large_delta_still_hits(t)
	await _test_death_during_active(t)
	await _test_projectile_commits_once(t)
	await _test_bows(t)
	await _test_spears(t)

func _valid_definition() -> AttackDefinition:
	var definition := AttackDefinition.new()
	definition.startup_seconds = 0.10
	definition.active_seconds = 0.12
	definition.recovery_seconds = 0.33
	return definition

func _test_definition_validation(t: Node) -> void:
	var definition := _valid_definition()
	t.assert_true(definition.validation_errors().is_empty(), "a positive finite timing and spatial definition validates")
	t.assert_true(is_equal_approx(definition.total_seconds(), 0.55), "total_seconds sums the three phases")
	# A plain Resource, not registry content: it has no content id of its own.
	t.assert_true(not "id" in definition, "AttackDefinition is a plain Resource, not a ContentDefinition")

	for invalid in [NAN, INF, -INF, 0.0, -0.5]:
		for field in ["startup_seconds", "active_seconds", "recovery_seconds"]:
			var broken := _valid_definition()
			broken.set(field, invalid)
			var errors := broken.validation_errors(&"test_weapon")
			t.assert_true(not errors.is_empty(), "%s = %s is rejected" % [field, invalid])
			t.assert_true(String(errors[0]).begins_with("test_weapon: "), "validation errors carry the owner id")

	for invalid in [NAN, INF, -INF, 0.0, -1.0]:
		var broken := _valid_definition()
		broken.range = invalid
		t.assert_true(not broken.validation_errors().is_empty(), "range = %s is rejected" % invalid)

	for invalid_size in [
		Vector2.ZERO,
		Vector2(-1.0, 20.0),
		Vector2(20.0, -1.0),
		Vector2(NAN, 20.0),
		Vector2(20.0, NAN),
		Vector2(INF, 20.0),
		Vector2(20.0, -INF),
	]:
		var broken := _valid_definition()
		broken.hitbox_size = invalid_size
		t.assert_true(not broken.validation_errors().is_empty(), "hitbox_size %s is rejected" % invalid_size)

	for invalid_offset in [Vector2(NAN, 0.0), Vector2(0.0, INF), Vector2(-INF, 0.0)]:
		var broken := _valid_definition()
		broken.hitbox_offset = invalid_offset
		t.assert_true(not broken.validation_errors().is_empty(), "hitbox_offset %s is rejected" % invalid_offset)

	for invalid_knockback in [Vector2(NAN, 0.0), Vector2(0.0, INF), Vector2(-INF, 0.0)]:
		var broken := _valid_definition()
		broken.knockback = invalid_knockback
		t.assert_true(not broken.validation_errors().is_empty(), "knockback %s is rejected" % invalid_knockback)

	for valid_knockback in [Vector2.ZERO, Vector2(-120.0, -40.0), Vector2(120.0, 40.0)]:
		var valid := _valid_definition()
		valid.knockback = valid_knockback
		t.assert_true(valid.validation_errors().is_empty(), "finite knockback %s is valid" % valid_knockback)
	var independent_geometry := _valid_definition()
	independent_geometry.range = 60.0
	independent_geometry.hitbox_size = Vector2(48.0, 20.0)
	t.assert_true(independent_geometry.validation_errors().is_empty(), "logical range and rectangle width may differ")

func _test_weapon_validation(t: Node) -> void:
	var weapon := WeaponDefinition.new()
	weapon.id = &"test_timing_weapon"
	weapon.display_name = "Timing test"
	t.assert_true(not weapon.validate_definition(ContentRegistry).is_empty(), "a weapon without an attack combo is invalid")
	weapon.attack_combo = CombatTestFixtures.single_step_combo(_valid_definition())
	t.assert_true(weapon.validate_definition(ContentRegistry).is_empty(), "a weapon with a valid one-step combo passes")
	t.assert_true(not "attack_range" in weapon, "WeaponDefinition no longer owns attack_range")
	t.assert_true(not "attack_definition" in weapon, "WeaponDefinition no longer owns a single attack_definition")
	weapon.attack_combo.steps[0].active_seconds = 0.0
	t.assert_true(not weapon.validate_definition(ContentRegistry).is_empty(), "invalid nested timing fails the weapon")
	weapon.attack_combo = CombatTestFixtures.single_step_combo(_valid_definition())
	weapon.attack_combo.steps[0].hitbox_offset.x = NAN
	t.assert_true(not weapon.validate_definition(ContentRegistry).is_empty(), "invalid nested spatial data fails the weapon")

	var shipped := ContentRegistry.get_definition(&"twig_sword") as WeaponDefinition
	var first_step := CombatTestFixtures.first_step(shipped)
	t.assert_true(shipped != null and first_step != null, "the shipped weapon carries an attack combo")
	t.assert_true(first_step.validation_errors(shipped.id).is_empty(), "the shipped weapon timing is valid")
	t.assert_true(is_equal_approx(first_step.total_seconds(), 0.55), "twig_sword keeps its 0.55s opening cadence")
	t.assert_equal(first_step.range, 52.0, "twig_sword range migrated unchanged")
	t.assert_equal(first_step.hitbox_size, Vector2(52.0, 30.0), "twig_sword hitbox size migrated unchanged")
	t.assert_equal(first_step.hitbox_offset, Vector2(26.0, 0.0), "twig_sword hitbox offset migrated unchanged")
	t.assert_equal(first_step.knockback, Vector2(120.0, -40.0), "twig_sword knockback migrated unchanged")
	t.assert_true(not "attack_cooldown" in shipped, "the legacy weapon cooldown field is gone")
	t.assert_true(not "attack_range" in shipped, "the legacy weapon range field is gone")

func _spawn_settlement_player(t: Node, layer: Node) -> PlayerActor:
	SceneRouter.register_world_layer(layer)
	t.assert_true(SceneRouter.go_to_settlement(), "attack timeline fixture loads the settlement")
	await t.get_tree().process_frame
	return t.get_tree().get_first_node_in_group(&"player") as PlayerActor

func _test_phase_durations_and_commit(t: Node) -> void:
	GameSession.start_new_game()
	var layer := Node.new()
	t.add_child(layer)
	var actor: PlayerActor = await _spawn_settlement_player(t, layer)
	var runtime := GameSession.get_player_runtime(GameSession.get_local_peer_id())
	var weapon := ContentRegistry.get_definition(&"twig_sword") as WeaponDefinition
	var timing := CombatTestFixtures.first_step(weapon)
	var commits: Array[int] = []
	actor.combat.attacked.connect(func() -> void: commits.append(1))
	# Regeneration runs in the same _process; freeze it so the spend is exact.
	actor.combat.stamina_regen_multiplier = 0.0

	t.assert_true(not "cooldown_remaining" in actor.combat, "the component no longer keeps a separate cooldown")
	t.assert_true(actor.combat.attack(1.0), "the attack request is accepted")
	t.assert_true(is_equal_approx(actor.combat.phase_remaining(), timing.startup_seconds), "the wind-up uses startup_seconds")
	t.assert_equal(commits.size(), 0, "nothing commits during the wind-up")

	# Part-way through the wind-up nothing has happened yet.
	actor.combat.physics_tick(timing.startup_seconds * 0.5)
	t.assert_equal(actor.combat_action.current_state(), CombatActionController.State.ATTACK_STARTUP, "the wind-up is still running one frame early")
	t.assert_true(not actor.combat.hitbox.active, "the hitbox is not live before the active phase")
	t.assert_equal(commits.size(), 0, "no commit before the active phase")

	var stamina_before := runtime.combat.stamina
	actor.combat.physics_tick(timing.startup_seconds * 0.5)
	t.assert_equal(actor.combat_action.current_state(), CombatActionController.State.ATTACK_ACTIVE, "the wind-up hands over to the active phase")
	t.assert_equal(commits.size(), 1, "entering the active phase commits the attack exactly once")
	t.assert_true(actor.combat.hitbox.active, "entering the active phase makes the hitbox live")
	t.assert_true(not "remaining" in actor.combat.hitbox, "the hitbox keeps no duration timer of its own")
	t.assert_equal(runtime.combat.stamina, stamina_before - weapon.stamina_cost, "stamina is spent on commit")
	t.assert_true(absf(actor.combat.phase_remaining() - timing.active_seconds) < 0.001, "the active phase uses active_seconds")

	actor.combat.physics_tick(timing.active_seconds)
	t.assert_equal(actor.combat_action.current_state(), CombatActionController.State.ATTACK_RECOVERY, "the active phase hands over to recovery")
	t.assert_equal(commits.size(), 1, "the attack does not re-commit when the active phase ends")
	t.assert_true(not actor.combat.hitbox.active, "leaving the active phase takes the hitbox down")
	t.assert_true(absf(actor.combat.phase_remaining() - timing.recovery_seconds) < 0.001, "recovery uses recovery_seconds")
	t.assert_equal(runtime.combat.stamina, stamina_before - weapon.stamina_cost, "recovery does not spend stamina again")

	actor.combat.physics_tick(timing.recovery_seconds * 0.5)
	t.assert_true(not actor.combat.attack(1.0), "a new attack is refused while recovery is still running")
	actor.combat.physics_tick(timing.recovery_seconds * 0.5)
	t.assert_true(actor.combat_action.is_idle(), "the attack ends at idle")
	t.assert_true(actor.combat.phase_remaining() <= 0.0, "no phase time is left after the attack")
	runtime.combat.stamina = runtime.combat.max_stamina
	t.assert_true(actor.combat.attack(1.0), "a new attack is accepted once the cycle completed")
	actor.combat.abort_attack()
	t.assert_true(actor.combat_action.is_idle() and actor.combat.phase_remaining() == 0.0, "abort clears both the state and the timer")

	layer.queue_free()
	await t.get_tree().process_frame
	await t.get_tree().process_frame

func _test_large_delta(t: Node) -> void:
	GameSession.start_new_game()
	var layer := Node.new()
	t.add_child(layer)
	var actor: PlayerActor = await _spawn_settlement_player(t, layer)
	var weapon := ContentRegistry.get_definition(&"twig_sword") as WeaponDefinition
	var timing := CombatTestFixtures.first_step(weapon)
	var commits: Array[int] = []
	var events: Array[Array] = []
	actor.combat.attacked.connect(func() -> void: commits.append(1))
	actor.combat_action.state_changed.connect(func(previous: int, current: int) -> void: events.append([previous, current]))

	# One frame longer than the whole timeline must still walk every phase once.
	t.assert_true(actor.combat.attack(1.0), "the large-delta fixture starts an attack")
	actor.combat.physics_tick(timing.total_seconds() + 1.0)
	t.assert_true(actor.combat_action.is_idle(), "an oversized delta still finishes the attack at idle")
	t.assert_equal(commits.size(), 1, "an oversized delta commits the attack exactly once")
	t.assert_equal(events.size(), 4, "an oversized delta still walks all four transitions")
	t.assert_true(actor.combat.phase_remaining() <= 0.0, "no phase time survives an oversized delta")

	# A delta that straddles a phase boundary must carry the surplus forward
	# instead of stretching the attack.
	events.clear()
	commits.clear()
	t.assert_true(actor.combat.attack(1.0), "the overflow fixture starts a second attack")
	actor.combat.physics_tick(timing.startup_seconds + timing.active_seconds * 0.5)
	t.assert_equal(actor.combat_action.current_state(), CombatActionController.State.ATTACK_ACTIVE, "a straddling delta lands inside the active phase")
	t.assert_true(absf(actor.combat.phase_remaining() - timing.active_seconds * 0.5) < 0.001, "the surplus is carried into the next phase")
	t.assert_equal(commits.size(), 1, "a straddling delta commits once")
	actor.combat.abort_attack()

	layer.queue_free()
	await t.get_tree().process_frame
	await t.get_tree().process_frame

func _test_projectile_commits_once(t: Node) -> void:
	GameSession.start_new_game()
	var layer := Node.new()
	t.add_child(layer)
	var actor: PlayerActor = await _spawn_settlement_player(t, layer)
	var timing := _valid_definition()
	var weapon := _register_projectile_weapon(timing)
	var replaced := _equip(weapon.id)
	var parent := actor.get_parent()
	var before := _projectile_count(parent)

	# Drive the real CombatComponent timeline, not the strategy directly.
	t.assert_true(actor.combat.attack(1.0), "the projectile attack request is accepted")
	t.assert_equal(_projectile_count(parent), before, "no projectile spawns when the wind-up starts")
	actor.combat.physics_tick(timing.startup_seconds * 0.5)
	t.assert_equal(_projectile_count(parent), before, "no projectile spawns during the wind-up")

	actor.combat.physics_tick(timing.startup_seconds * 0.5)
	t.assert_equal(actor.combat_action.current_state(), CombatActionController.State.ATTACK_ACTIVE, "the projectile attack reaches the active phase")
	t.assert_equal(_projectile_count(parent), before + 1, "entering the active phase spawns exactly one projectile")
	var projectile := _first_projectile(parent)
	t.assert_true(projectile != null and is_equal_approx(projectile.distance_remaining, timing.range), "projectile travel distance comes from AttackDefinition.range")
	t.assert_equal(projectile.context.knockback, timing.knockback, "projectile reuses the attack-start DamageContext knockback snapshot")

	actor.combat.physics_tick(timing.active_seconds * 0.5)
	t.assert_equal(_projectile_count(parent), before + 1, "no extra projectile spawns during the active phase")
	actor.combat.physics_tick(timing.active_seconds)
	t.assert_equal(actor.combat_action.current_state(), CombatActionController.State.ATTACK_RECOVERY, "the projectile attack reaches recovery")
	t.assert_equal(_projectile_count(parent), before + 1, "no extra projectile spawns on entering recovery")
	actor.combat.physics_tick(timing.recovery_seconds)
	t.assert_true(actor.combat_action.is_idle(), "the projectile attack ends at idle")
	t.assert_equal(_projectile_count(parent), before + 1, "one whole attack cycle spawns exactly one projectile")

	for child in parent.get_children():
		if child is ProjectileAttack:
			child.queue_free()
	_restore_equipment(replaced, weapon.id)
	layer.queue_free()
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	GameSession.start_new_game()

func _test_spears(t: Node) -> void:
	GameSession.start_new_game()
	var layer := Node.new()
	t.add_child(layer)
	var actor: PlayerActor = await _spawn_settlement_player(t, layer)
	actor.set_physics_process(false)
	var player := actor.player_state()
	var storage := GameSession.settlement.storage
	storage.add_item(&"tree_bark", 2)
	storage.add_item(&"moss_fiber", 2)
	storage.add_item(&"rusty_scrap", 7)
	t.assert_true(GameSession.craft(&"twig_spear_recipe").success, "craft twig spear at base bench")
	t.assert_true(not GameSession.craft(&"fork_spear_recipe").success, "fork requires upgraded bench")
	t.assert_true(GameSession.upgrade_facility(&"workbench") and GameSession.craft(&"fork_spear_recipe").success, "craft fork after upgrade")
	var items := PlayerItemCommandService.new(ContentRegistry)
	var enemy: EnemyAgent = await _spawn_enemy_in_range(t, actor)
	var id := GameSession.get_local_player_id()
	var personal := GameSession.progression.get_personal_progression(id)
	var combat := actor.combat
	for weapon_id: StringName in [&"twig_spear", &"fork_spear", &"twig_sword"]:
		for stack in player.inventory.stacks():
			if stack.item_id == weapon_id:
				t.assert_true(items.try_equip(player, stack.instance_id).success, "equip %s" % weapon_id)
				break
		var weapon := combat.equipped_weapon()
		t.assert_equal(weapon.id, weapon_id, "equipped the expected weapon")
		var step := weapon.attack_combo.step(0)
		for facing: float in [1.0, -1.0]:
			var trained := facing < 0
			if trained:
				personal.perks.restore({&"perk_spear_power": 1, &"perk_spear_breath": 1, &"perk_spear_impact": 1})
			else:
				personal.perks.restore({})
			GameSession.apply_perks(id)
			var bonus := trained and weapon_id != &"twig_sword"
			enemy.global_position = actor.global_position + Vector2(78 * facing, 0)
			enemy.depth = actor.movement.depth
			await t.get_tree().physics_frame
			combat.stamina_regen_multiplier = 0.0
			var stamina := combat.current_stamina()
			var health := enemy.health.current_health
			t.assert_true(combat.attack(facing), "start melee attack without ammo")
			t.assert_true(not combat.hitbox.active, "no hit during wind-up")
			combat.physics_tick(step.startup_seconds)
			var damage := weapon.base_damage + player.stats.value(&"attack_power") + (3 if bonus else 0)
			t.assert_equal(combat.hitbox.context.amount, damage, "training affects only spears")
			t.assert_equal(combat.hitbox.context.knockback.x, facing * (step.knockback.x + (60 if bonus else 0)), "outward knockback")
			t.assert_equal(stamina - combat.current_stamina(), weapon.stamina_cost - (2 if bonus else 0), "light grip cost")
			combat.hitbox._sweep_overlaps_now()
			t.assert_equal(health - enemy.health.current_health, 0.0 if weapon_id == &"twig_sword" else damage, "only a spear reaches 78 and hits once")
			combat.physics_tick(step.total_seconds())
			t.assert_true(not combat.hitbox.active, "hitbox retracts")
	layer.queue_free()
	await t.get_tree().process_frame
	GameSession.start_new_game()

func _test_bows(t: Node) -> void:
	GameSession.start_new_game()
	var layer := Node.new()
	t.add_child(layer)
	var actor: PlayerActor = await _spawn_settlement_player(t, layer)
	actor.set_physics_process(false)
	actor.combat.stamina_regen_multiplier = 0.0
	var player := actor.player_state()
	var bag := player.inventory
	var storage := GameSession.settlement.storage
	storage.add_item(&"tree_bark", 4)
	storage.add_item(&"moss_fiber", 5)
	storage.add_item(&"rusty_scrap", 7)
	t.assert_true(GameSession.craft(&"wooden_bow_recipe").success, "base workbench crafts wooden bow")
	t.assert_true(not GameSession.craft(&"safety_pin_bow_recipe").success, "pin bow requires an upgrade")
	t.assert_true(GameSession.upgrade_facility(&"workbench") and GameSession.craft(&"safety_pin_bow_recipe").success, "upgraded bench crafts pin bow")
	var items := PlayerItemCommandService.new(ContentRegistry)
	var ids := {}
	for stack in bag.stacks():
		ids[stack.item_id] = stack.instance_id
	t.assert_true(items.try_equip(player, ids.get(&"wooden_bow", "")).success, "equip crafted wooden bow")
	t.assert_true(not actor.combat.attack(1.0), "no arrows means no wind-up")
	t.assert_true(GameSession.craft(&"arrow_recipe").success and bag.count(&"arrow") == 12, "craft one bundle into the main bag")
	var before := actor.combat.current_stamina()
	actor.combat.attack(1.0)
	actor.combat.abort_attack()
	t.assert_equal(bag.count(&"arrow"), 12, "interruption keeps the arrow")
	actor.combat.attack(1.0)
	bag.remove_item(&"arrow", 12)
	actor.combat.physics_tick(1.0)
	t.assert_true(actor.combat_action.is_idle() and actor.combat.current_stamina() == before, "losing ammo cancels without cost")
	bag.add_item(&"arrow", 2)
	actor.combat.attack(1.0)
	t.assert_true(items.try_equip(player, ids.get(&"safety_pin_bow", "")).success, "equip crafted pin bow")
	actor.combat.physics_tick(1.0)
	t.assert_true(bag.count(&"arrow") == 2 and _projectile_count(actor.get_parent()) == 0, "changing bows cancels the pending shot")
	var enemy: EnemyAgent = await _spawn_enemy_in_range(t, actor)
	for facing: float in [-1.0, 1.0]:
		if facing > 0.0:
			items.try_equip(player, ids[&"wooden_bow"])
		var weapon := actor.combat.equipped_weapon()
		var step := weapon.attack_combo.step(0)
		var arrows := bag.count(&"arrow")
		enemy.global_position = actor.global_position + Vector2(110 * facing, 6)
		enemy.depth = actor.movement.depth
		await t.get_tree().physics_frame
		var health := enemy.health.current_health
		t.assert_true(actor.combat.attack(facing, Vector2(-facing * 140, -80)), "draw equipped bow")
		actor.facing = -facing
		t.assert_equal(bag.count(&"arrow"), arrows, "draw costs nothing")
		actor.combat.physics_tick(step.startup_seconds)
		var shot := _first_projectile(actor.get_parent()) as PlayerArrow
		t.assert_true(shot != null and shot.direction == facing and shot.flight == Vector2(facing, 0), "no aim perk ignores injected target")
		t.assert_equal(bag.count(&"arrow"), arrows - 1, "release consumes one arrow")
		actor.combat.physics_tick(step.total_seconds())
		t.assert_equal(_projectile_count(actor.get_parent()), 1, "one projectile per shot")
		if shot != null:
			shot._physics_process(0.5)
			t.assert_true(shot.is_queued_for_deletion() and enemy.health.current_health < health, "sweep hits once even across a long tick")
		await t.get_tree().process_frame
	t.assert_true(not actor.combat.attack(1.0), "last arrow spent")
	var id := GameSession.get_local_player_id()
	var personal := GameSession.progression.get_personal_progression(id)
	personal.perks.restore({&"perk_bow_aim": 1, &"perk_bow_breath": 1, &"perk_bow_power": 1, &"perk_bow_impact": 1})
	GameSession.apply_perks(id)
	bag.add_item(&"arrow", 3)
	t.assert_true(not actor.network_combat._server_execute_attack(actor.peer_id, 20, Vector2(NAN, 1)).success, "reject nonfinite aim")
	t.assert_true(not actor.network_combat._server_execute_attack(actor.peer_id, 20, Vector2.RIGHT).success, "invalid aim consumes sequence")
	for target: Vector2 in [Vector2(-140,-80), Vector2(150,-100), Vector2(0,-140)]:
		var bow := actor.combat.equipped_weapon()
		var draw := bow.attack_combo.step(0)
		before = actor.combat.current_stamina()
		t.assert_true(actor.combat.attack(-1.0, target), "start aimed shot")
		# Survival updates can restore regeneration between awaited frames.
		actor.combat.stamina_regen_multiplier = 0.0
		actor.combat.physics_tick(draw.startup_seconds)
		var aimed := _first_projectile(actor.get_parent()) as PlayerArrow
		t.assert_true(aimed != null, "aimed shot released")
		if aimed != null:
			var to_cursor := actor.global_position + target - (aimed.projected_position() - Vector2.DOWN * actor.movement.depth * sin(GroundSpace.PITCH))
			t.assert_true(absf(to_cursor.cross(aimed.flight)) < 0.001 and to_cursor.dot(aimed.flight) > 0, "shaft travels through cursor")
			t.assert_equal(aimed.context.amount, bow.base_damage + player.stats.value(&"attack_power") + 3, "bow power")
			t.assert_true(is_equal_approx(aimed.context.knockback.dot(aimed.flight), draw.knockback.x + 60), "impact along shot")
			t.assert_equal(before - actor.combat.current_stamina(), bow.stamina_cost - 2, "steady breath on release")
			aimed.queue_free()
		actor.combat.physics_tick(draw.total_seconds())
		await t.get_tree().process_frame
	t.assert_equal(bag.count(&"arrow"), 0, "one arrow spent per aimed shot")
	await _test_depth_shots(t, actor, enemy, ids[&"safety_pin_bow"])
	layer.queue_free()
	await t.get_tree().process_frame
	GameSession.start_new_game()

## Two overlapping physics bodies at opposite depths must be distinguishable
## from the projected cursor, including vertical shots and elevated enemies.
func _test_depth_shots(t: Node, actor: PlayerActor, back: EnemyAgent, pin_id: String) -> void:
	var front := await _spawn_enemy_in_range(t, actor)
	var player := actor.player_state()
	player.inventory.add_item(&"arrow", 8)
	front.depth = 110
	back.depth = -130
	actor.movement.depth = 22
	for side in [1.0, -1.0]:
		if side < 0:
			t.assert_true(PlayerItemCommandService.new(ContentRegistry).try_equip(player, pin_id).success, "pin bow for left shots")
		var bow := actor.combat.equipped_weapon()
		var draw := bow.attack_combo.step(0)
		actor.combat.combat_runtime.reset(100.0)
		for offset: Vector2 in [Vector2(side * 160, -32), Vector2.ZERO]:
			front.global_position = actor.global_position + offset
			back.global_position = front.global_position
			await t.get_tree().physics_frame
			for victim: EnemyAgent in [front, back]:
				var other := back if victim == front else front
				var old_health := victim.health.current_health
				var other_health := other.health.current_health
				var target := offset + Vector2.DOWN * (victim.depth - actor.movement.depth) * sin(GroundSpace.PITCH)
				t.assert_true(actor.combat.attack(-side, target), "start XYZ shot")
				actor.combat.physics_tick(draw.startup_seconds)
				var shot := _first_projectile(actor.get_parent()) as PlayerArrow
				t.assert_true(shot != null, "XYZ arrow was fired")
				if shot != null:
					var remaining := victim.global_position - shot.global_position
					var xyz := Vector3(remaining.x, remaining.y, victim.depth - shot._attack_depth)
					t.assert_true(xyz.cross(shot.trajectory).length() < 0.01, "true flight line crosses monster center")
					shot._physics_process(1.0)
					t.assert_true(shot.is_queued_for_deletion(), "shot stops on target")
				t.assert_true(victim.health.current_health < old_health, "damaged intended enemy at Z=%s, XY=%s" % [victim.depth, offset])
				t.assert_equal(other.health.current_health, other_health, "overlapping enemy on the wrong lane is unharmed")
				actor.combat.physics_tick(draw.total_seconds())
				await t.get_tree().process_frame
	t.assert_equal(player.inventory.count(&"arrow"), 0, "one arrow per depth shot")
	await _test_overlapping_targets(t, actor, back, front)

func _test_overlapping_targets(t: Node, actor: PlayerActor, back: EnemyAgent, front: EnemyAgent) -> void:
	# Both hurtboxes intersect the arrow tip in the same sweep step.
	actor.movement.depth = 0
	actor.player_state().inventory.add_item(&"arrow", 2)
	actor.combat.combat_runtime.reset(100.0)
	var center := Vector2(148, 0)
	back.global_position = actor.global_position + center
	front.global_position = back.global_position
	back.depth = -10
	front.depth = 10
	await t.get_tree().physics_frame
	t.assert_equal(PlayerArrow.target_under_cursor(actor, center), front, "exact overlap favors the front monster")
	t.assert_true(PlayerArrow.target_under_cursor(actor, center + Vector2.UP * 80) == null, "empty space clears selection")
	for victim: EnemyAgent in [back, front]:
		var other := front if victim == back else back
		var before := victim.health.current_health
		var other_hp := other.health.current_health
		var cursor := center + Vector2.DOWN * victim.depth * sin(GroundSpace.PITCH)
		t.assert_equal(PlayerArrow.target_under_cursor(actor, cursor), victim, "closest projected monster selected")
		t.assert_true(actor.combat.attack(1, cursor), "draw on overlapped monster")
		var draw := actor.combat.current_attack_definition()
		actor.combat.physics_tick(draw.startup_seconds)
		var arrow := _first_projectile(actor.get_parent()) as PlayerArrow
		if arrow != null:
			arrow._physics_process(0.5)
		t.assert_true(victim.health.current_health < before, "shot hits highlighted monster")
		t.assert_equal(other.health.current_health, other_hp, "other simultaneous collision not damaged")
		actor.combat.physics_tick(draw.total_seconds())
		await t.get_tree().process_frame
	front.health.current_health = 0
	t.assert_equal(PlayerArrow.target_under_cursor(actor, center), back, "dead target excluded")
	back.queue_free()
	t.assert_true(PlayerArrow.target_under_cursor(actor, center) == null, "departing monster excluded")

## Registers a throwaway weapon so the real attack path can resolve it, exactly
## like any other equipped item. Removed again by [method _restore_equipment].
func _register_projectile_weapon(timing: AttackDefinition) -> WeaponDefinition:
	var weapon := WeaponDefinition.new()
	weapon.id = &"test_timeline_projectile"
	weapon.display_name = "Timeline projectile"
	weapon.category = ItemDefinition.ItemCategory.WEAPON
	weapon.max_stack = 1
	weapon.max_durability = 10
	weapon.equipment_slot = EquipmentDefinition.EquipmentSlot.MAIN_HAND
	weapon.attack_mode = WeaponDefinition.AttackMode.PROJECTILE
	timing.range = 180.0
	weapon.stamina_cost = 1.0
	weapon.attack_combo = CombatTestFixtures.single_step_combo(timing)
	weapon.attack_scene = load("res://tests/fixtures/projectile_attack.tscn") as PackedScene
	ContentRegistry._definitions[weapon.id] = weapon
	return weapon

func _equip(item_id: StringName) -> ItemStack:
	var stack := ItemStack.new(item_id, 1)
	stack.durability = 10
	return GameSession.player.equipment.equip(stack)

func _restore_equipment(previous: ItemStack, temporary_id: StringName) -> void:
	GameSession.player.equipment.unequip(EquipmentDefinition.EquipmentSlot.MAIN_HAND)
	if previous != null:
		GameSession.player.equipment.equip(previous)
	ContentRegistry._definitions.erase(temporary_id)

## Puts a real enemy in reach of the player's hitbox. Contact invulnerability is
## removed so that a second hit would actually land — only the hitbox's own
## per-attack target list may prevent it.
func _spawn_enemy_in_range(t: Node, actor: PlayerActor) -> EnemyAgent:
	var definition := ContentRegistry.get_definition(&"sewer_beetle") as EnemyDefinition
	var enemy := definition.actor_scene.instantiate() as EnemyAgent
	enemy.setup_enemy(definition, 1, true, actor.world_id)
	actor.get_parent().add_child(enemy)
	await t.get_tree().process_frame
	enemy.set_physics_process(false)
	enemy.global_position = actor.global_position + Vector2(26.0, 0.0)
	enemy.health.invulnerability_seconds = 0.0
	# Deep health pool so repeated fixtures measure damage rather than a death,
	# and no contact invulnerability, so only the hitbox's per-attack target list
	# can stop a second hit.
	enemy.health.max_health = 1000.0
	enemy.health.current_health = 1000.0
	await t.get_tree().physics_frame
	return enemy

func _test_hitbox_lifecycle_and_abort(t: Node) -> void:
	GameSession.start_new_game()
	var layer := Node.new()
	t.add_child(layer)
	var actor: PlayerActor = await _spawn_settlement_player(t, layer)
	var runtime := GameSession.get_player_runtime(GameSession.get_local_peer_id())
	var weapon := ContentRegistry.get_definition(&"twig_sword") as WeaponDefinition
	var timing := CombatTestFixtures.first_step(weapon)
	actor.combat.stamina_regen_multiplier = 0.0

	t.assert_true(not actor.combat.hitbox.active, "the hitbox is inactive while idle")

	# Abort during the wind-up: nothing was ever committed.
	var stamina_before := runtime.combat.stamina
	t.assert_true(actor.combat.attack(1.0), "the abort fixture starts an attack")
	t.assert_true(not actor.combat.hitbox.active, "the hitbox is inactive during the wind-up")
	actor.combat.abort_attack()
	t.assert_true(actor.combat_action.is_idle(), "aborting the wind-up returns to idle")
	t.assert_equal(actor.combat.phase_remaining(), 0.0, "aborting the wind-up clears the phase timer")
	t.assert_true(not actor.combat.hitbox.active, "aborting the wind-up leaves the hitbox inactive")
	t.assert_equal(runtime.combat.stamina, stamina_before, "aborting the wind-up spends no stamina")

	# Abort during the active phase: the hitbox goes down immediately and the
	# stamina already committed is not refunded.
	t.assert_true(actor.combat.attack(1.0), "the abort fixture starts a second attack")
	actor.combat.physics_tick(timing.startup_seconds)
	t.assert_true(actor.combat.hitbox.active, "the hitbox is live during the active phase")
	var stamina_committed := runtime.combat.stamina
	t.assert_equal(stamina_committed, stamina_before - weapon.stamina_cost, "the active phase committed the stamina")
	actor.combat.abort_attack()
	t.assert_true(actor.combat_action.is_idle(), "aborting the active phase returns to idle")
	t.assert_true(not actor.combat.hitbox.active, "aborting the active phase takes the hitbox down immediately")
	t.assert_equal(runtime.combat.stamina, stamina_committed, "aborting after commit does not refund stamina")
	actor.combat.abort_attack()
	t.assert_true(actor.combat_action.is_idle() and not actor.combat.hitbox.active, "abort is safe to call again")

	# Abort during recovery, where the hitbox is already down.
	runtime.combat.stamina = runtime.combat.max_stamina
	t.assert_true(actor.combat.attack(1.0), "the abort fixture starts a third attack")
	actor.combat.physics_tick(timing.startup_seconds + timing.active_seconds)
	t.assert_equal(actor.combat_action.current_state(), CombatActionController.State.ATTACK_RECOVERY, "the third attack reaches recovery")
	t.assert_true(not actor.combat.hitbox.active, "the hitbox is inactive during recovery")
	actor.combat.abort_attack()
	t.assert_true(actor.combat_action.is_idle() and not actor.combat.hitbox.active, "aborting recovery is safe")

	layer.queue_free()
	await t.get_tree().process_frame
	await t.get_tree().process_frame

func _test_depth_entry(t: Node) -> void:
	GameSession.start_new_game()
	var layer := Node.new()
	t.add_child(layer)
	var actor: PlayerActor = await _spawn_settlement_player(t, layer)
	actor.set_physics_process(false)
	var enemy: EnemyAgent = await _spawn_enemy_in_range(t, actor)
	var hitbox := actor.combat.hitbox
	hitbox.configure_geometry(Vector2(52, 30), Vector2(26, 0), 1.0)
	enemy.depth = GroundSpace.MELEE_REACH + 3.0
	var before := enemy.health.current_health
	hitbox.activate(DamageContext.new(7.0, &"physical", actor, &"player"))
	for tick in 3:
		await t.get_tree().physics_frame
	t.assert_true(hitbox.overlaps_area(enemy.hurtbox) and enemy.health.current_health == before, "projected overlap alone misses")
	enemy.depth = GroundSpace.MELEE_REACH
	for tick in 3:
		await t.get_tree().physics_frame
	t.assert_equal(enemy.health.current_health, before - 7.0, "depth-only entry during one active window hits exactly once")
	hitbox.deactivate()
	layer.queue_free()
	await t.get_tree().process_frame

func _test_large_delta_still_hits(t: Node) -> void:
	GameSession.start_new_game()
	var layer := Node.new()
	t.add_child(layer)
	var actor: PlayerActor = await _spawn_settlement_player(t, layer)
	var runtime := GameSession.get_player_runtime(GameSession.get_local_peer_id())
	var weapon := ContentRegistry.get_definition(&"twig_sword") as WeaponDefinition
	var timing := CombatTestFixtures.first_step(weapon)
	var enemy: EnemyAgent = await _spawn_enemy_in_range(t, actor)
	actor.facing = 1.0
	# Survival updates can reset this during the awaited frames above, so freeze
	# regeneration only once the fixture is fully in place.
	actor.combat.stamina_regen_multiplier = 0.0
	var commits: Array[int] = []
	actor.combat.attacked.connect(func() -> void: commits.append(1))

	# One frame swallows the whole timeline. The attack must still land, exactly
	# once, instead of being committed and then silently disappearing.
	var enemy_health_before := enemy.health.current_health
	var stamina_before := runtime.combat.stamina
	t.assert_true(actor.combat.attack(1.0), "the oversized-delta fixture starts an attack")
	actor.combat.physics_tick(timing.total_seconds() + 1.0)
	t.assert_equal(commits.size(), 1, "an oversized delta commits exactly once")
	t.assert_equal(runtime.combat.stamina, stamina_before - weapon.stamina_cost, "an oversized delta spends stamina exactly once")
	t.assert_true(actor.combat_action.is_idle(), "an oversized delta ends the attack at idle")
	t.assert_true(not actor.combat.hitbox.active, "an oversized delta leaves the hitbox inactive")
	var expected_damage := weapon.base_damage + GameSession.player.stats.value(&"attack_power")
	t.assert_true(enemy.health.current_health < enemy_health_before, "an oversized delta still lands the melee hit")
	t.assert_true(is_equal_approx(enemy_health_before - enemy.health.current_health, expected_damage), "the oversized-delta hit lands exactly once")

	# A delta that covers most of startup plus active must behave the same way.
	runtime.combat.stamina = runtime.combat.max_stamina
	var second_before := enemy.health.current_health
	t.assert_true(actor.combat.attack(1.0), "the fixture starts a second oversized attack")
	actor.combat.physics_tick(timing.startup_seconds + timing.active_seconds)
	t.assert_equal(commits.size(), 2, "the second oversized delta commits once more")
	t.assert_true(is_equal_approx(second_before - enemy.health.current_health, expected_damage), "the second oversized hit also lands exactly once")
	actor.combat.abort_attack()

	enemy.queue_free()
	layer.queue_free()
	await t.get_tree().process_frame
	await t.get_tree().process_frame

func _test_death_during_active(t: Node) -> void:
	GameSession.start_new_game()
	var layer := Node.new()
	t.add_child(layer)
	var actor: PlayerActor = await _spawn_settlement_player(t, layer)
	var weapon := ContentRegistry.get_definition(&"twig_sword") as WeaponDefinition
	var timing := CombatTestFixtures.first_step(weapon)
	var enemy: EnemyAgent = await _spawn_enemy_in_range(t, actor)
	actor.facing = 1.0
	actor.combat.stamina_regen_multiplier = 0.0

	t.assert_true(actor.combat.attack(1.0), "the death fixture starts an attack")
	actor.combat.physics_tick(timing.startup_seconds)
	t.assert_true(actor.combat.hitbox.active, "the attack is live before the player dies")
	var health_after_hit := enemy.health.current_health

	actor._on_died(DamageContext.new(999.0, &"test", actor, &"environment"))
	t.assert_true(actor.combat_action.is_idle(), "dying mid-attack returns the action axis to idle")
	t.assert_true(not actor.combat.hitbox.active, "dying mid-attack takes the hitbox down immediately")
	t.assert_equal(actor.combat.phase_remaining(), 0.0, "dying mid-attack clears the phase timer")

	# A dead player's hitbox must not keep dealing damage.
	var second_enemy: EnemyAgent = await _spawn_enemy_in_range(t, actor)
	actor.combat.hitbox._sweep_overlaps_now()
	t.assert_equal(second_enemy.health.current_health, second_enemy.health.max_health, "a dead player's hitbox deals no further damage")
	t.assert_equal(enemy.health.current_health, health_after_hit, "the original target takes no extra damage after death")

	enemy.queue_free()
	second_enemy.queue_free()
	layer.queue_free()
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	GameSession.start_new_game()

func _projectile_count(parent: Node) -> int:
	var count := 0
	for child in parent.get_children():
		if child is ProjectileAttack:
			count += 1
	return count

func _first_projectile(parent: Node) -> ProjectileAttack:
	for child in parent.get_children():
		if child is ProjectileAttack:
			return child
	return null
