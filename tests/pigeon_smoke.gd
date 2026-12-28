extends "res://tests/roadside_smoke.gd"
## Run with --fixed-fps 60. Isolate enemy damage from the traffic cycle.

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(24)
	var actor := _actor()
	var gate := actor.get_parent().get_node("sewer_gate") as InteractionTarget
	await _walk(actor, gate.position.x)
	actor.interaction.try_interact(actor)
	await frames(24)
	actor = _actor()
	var road := actor.get_parent()
	road.get_node("CrossingFlow").set_physics_process(false)
	var enemies := road.get_node("EnemySpawnManager") as EnemySpawnManager
	var birds: Dictionary[StringName, EnemyAgent] = {}
	for enemy: EnemyAgent in enemies._enemies.values():
		birds[enemy.definition.id] = enemy
	if DisplayServer.get_name() != "headless":
		await wait_for_environment(road)
		var traffic := road.get_node("Diorama/Stage/Set/CrossingTraffic") as Traffic
		traffic.set_process(false)
		traffic.show_phase(0)
	var diver := birds[&"pigeon_diver"]
	actor.position.x = diver.patrol_origin.x - 120
	var before := actor.health.current_health
	var left := false
	var right := false
	for frame in 300:
		left = left or diver.position.x < actor.position.x - 60
		right = right or diver.position.x > actor.position.x + 60
		if diver.current_state_id == &"attack":
			break
		await get_tree().physics_frame
	check(left and right and diver.current_state_id == &"attack", "circles both sides before diving")
	await frames(9)
	if DisplayServer.get_name() != "headless":
		await capture("pigeon_orbit")
	await frames(27)
	check(actor.health.current_health < before, "dive connects")
	await frames(24)
	await _wait_for_attack(diver)
	before = actor.health.current_health
	actor.position.x -= 140
	await frames(50)
	check(actor.health.current_health == before, "moving away avoids locked dive")
	var bruiser := birds[&"pigeon_bruiser"]
	actor.position.x = bruiser.position.x - 140
	actor.movement.depth = bruiser.depth
	await _wait_for_attack(bruiser)
	check(bruiser.is_on_floor(), "bruiser approaches on foot")
	await frames(21)
	if DisplayServer.get_name() != "headless":
		await capture("pigeon_peck")
	check(actor.health.current_health < before, "peck connects")
	before = actor.health.current_health
	await frames(36)
	if DisplayServer.get_name() != "headless":
		await capture("pigeon_sweep")
	check(bruiser.is_on_floor() and actor.health.current_health < before, "grounded wing sweep connects")
	await _traffic_reactions(road.get_node("CrossingFlow"), actor, diver, bruiser)
	for audio_player in boot.find_children("*", "AudioStreamPlayer", true, false):
		audio_player.stop()
	await frames(30)
	print("PIGEON SMOKE failures: ", failures)
	get_tree().quit(1 if failures else 0)

func _wait_for_attack(bird: EnemyAgent) -> void:
	for frame in 360:
		if bird.current_state_id == &"attack":
			return
		await get_tree().physics_frame
	check(false, "expected attack from " + bird.definition.id)

func _traffic_reactions(flow: Traffic.Flow, actor: PlayerActor, diver: EnemyAgent, bruiser: EnemyAgent) -> void:
	actor.health.god_mode = true
	await frames(25)
	actor.position.x = 1060
	actor.movement.depth = -100
	actor.velocity = Vector2.ZERO
	diver.position = Vector2(1040, 383)
	bruiser.position.x = flow.width - 1180
	bruiser.depth = 70
	var birds: Array[EnemyAgent] = [diver, bruiser]
	flow.resolve(Traffic.Flow.WARNING_START - 0.01)
	check(diver.refuge_bounds == Vector2.ZERO and bruiser.refuge_bounds == Vector2.ZERO, "no evacuation before blinking")
	if DisplayServer.get_name() != "headless":
		var traffic := flow.get_parent().get_node("Diorama/Stage/Set/CrossingTraffic") as Traffic
		traffic.show_phase(Traffic.Flow.WARNING_START)
		check(traffic.remaining_seconds == 5 and not traffic.walk.visible and not traffic.wait.visible, "first blue blink")
	flow.resolve(Traffic.Flow.WARNING_START)
	await frames(15)
	for bird in birds:
		check(bird.velocity.x * (-1 if bird == diver else 1) > 0 and bird.reaction == DamageContext.Reaction.SWEAT, "first blue blink interrupts combat for evacuation")
		var effect := bird.get_node("OverheadEffect") as AnimatedSprite2D
		check(effect.visible and effect.animation == &"sweat", "sweat is a separate animation")
	if DisplayServer.get_name() != "headless":
		await capture("pigeon_escape")
	flow.resolve(Traffic.Flow.WARNING_START + 0.75)
	await frames(110)
	flow.resolve(Traffic.Flow.WALK)
	if DisplayServer.get_name() != "headless":
		var traffic := flow.get_parent().get_node("Diorama/Stage/Set/CrossingTraffic") as Traffic
		traffic.show_phase(Traffic.Flow.WALK)
	for bird in birds:
		check(bird.reaction == DamageContext.Reaction.NONE, "sweat stops on the sidewalk")
		var start := bird.position.x
		await frames(35)
		check(absf(start - bird.position.x) > 4 and bird.player == null, "patrol without targeting the road")
	for bird in birds:
		var left := bird == diver
		var curb := Traffic.Flow.SIDEWALK_WIDTH if left else flow.width - Traffic.Flow.SIDEWALK_WIDTH
		var toward_road := 1.0 if left else -1.0
		actor.position.x = curb - toward_road * 12.0
		actor.movement.depth = bird.depth
		var stayed_inside := true
		for frame in 360:
			stayed_inside = stayed_inside and (bird.position.x - curb) * toward_road <= 0.0
			if bird.current_state_id == &"attack":
				break
			await get_tree().physics_frame
		check(stayed_inside and bird.current_state_id == &"attack" and bird.player == actor, "attack on same sidewalk")
		await frames(32)
		check((bird.position.x - curb) * toward_road <= 0.0, "strike stays behind curb")
		actor.position.x = curb + toward_road * 8.0
		await frames(60)
		check(bird.player == null and bird.current_state_id != &"attack", "stop when target steps into road")
		check((bird.position.x - curb) * toward_road <= 0.0, "no pursuit onto asphalt")
	actor.position.x = 1060
	actor.movement.depth = -100
	flow.resolve(0)
	await frames(3)
	check(diver.refuge_bounds == Vector2.ZERO and bruiser.refuge_bounds == Vector2.ZERO, "blue releases both birds")
	# Put both in the same passing car's path. A hit on one must not shield the other.
	diver.position = Vector2(905, 383)
	bruiser.position.x = 1100
	bruiser.depth = 70
	var before := [diver.health.current_health, bruiser.health.current_health]
	flow.resolve(Traffic.Flow.WALK + 1.6)
	await frames(18)
	for i in birds.size():
		var bird := birds[i]
		check(bird.health.current_health == before[i] - Traffic.Flow.PIGEON_DAMAGE, "vehicle damages each bird")
		check(bird.current_state_id == &"hurt" and bird.stun_remaining > 1.5, "stun interrupts escape")
		check(bird.position.y < bird.patrol_origin.y - 15, "vehicle launches bird")
		var effect := bird.get_node("OverheadEffect") as AnimatedSprite2D
		check(effect.visible and effect.animation in [&"stars", &"chicks"], "orbit effect over hurt pose")
		var snapshot := EnemyRuntimeSnapshot.from_payload(bird.network.make_snapshot().to_payload())
		check(snapshot.error_message.is_empty() and snapshot.reaction == bird.reaction, "replica receives chosen effect")
	if DisplayServer.get_name() != "headless":
		await capture("pigeon_stun")
	await frames(94)
	check(diver.stun_remaining > 0 and bruiser.stun_remaining > 0, "both stunned before two seconds")
	await frames(14)
	check(diver.stun_remaining == 0 and bruiser.stun_remaining == 0, "both recover after two seconds")
	check(diver.velocity.x < 0 and bruiser.velocity.x < 0, "escape resumes on red")

	# Let both birds get clear of the previous pass before testing a new cycle.
	await frames(165)
	await _curb_knockback(flow, actor, diver, 1.0)
	await _curb_knockback(flow, actor, bruiser, -1.0)
	await frames(180)
	await _vehicle_kill_credit(flow, actor, diver, bruiser)

func _curb_knockback(flow: Traffic.Flow, actor: PlayerActor, bird: EnemyAgent, direction: float) -> void:
	var curb := Traffic.Flow.SIDEWALK_WIDTH if direction > 0 else flow.width - Traffic.Flow.SIDEWALK_WIDTH
	var weapon := ContentRegistry.get_definition(&"twig_sword") as WeaponDefinition
	var shove := weapon.attack_combo.step(0).knockback
	shove.x *= direction
	flow.resolve(0)
	bird.position.x = curb - direction * 40.0
	flow.resolve(Traffic.Flow.WARNING_START)
	check(bird.hurtbox.receive_hit(DamageContext.new(1.0, &"physical", actor, &"player", shove)), "warning hit")
	check(bird.push_remaining == 0.0, "no enhanced shove during blinking blue")
	await frames(26)
	flow.resolve(Traffic.Flow.WALK)
	bird.position.x = curb - direction * 40.0
	check(bird.hurtbox.receive_hit(DamageContext.new(1.0, &"physical", actor, &"player", -shove)), "inward hit")
	check(bird.push_remaining == 0.0, "no enhanced shove away from traffic")
	await frames(26)
	for passing in [false, true]:
		flow.resolve(0)
		bird.position.x = curb - direction * 40.0
		bird.depth = 0.0
		actor.position.x = bird.position.x - direction * 48.0
		actor.movement.depth = 0.0
		bird.health.heal(bird.health.max_health)
		var start := Traffic.Flow.WALK + (2.0 if passing else 4.6)
		flow.resolve(start)
		# Use the starter attack's impulse but leave both birds alive to check stun.
		check(bird.hurtbox.receive_hit(DamageContext.new(1.0, &"physical", actor, &"player", shove)), "player hit accepted")
		var after_attack := bird.health.current_health
		for frame in 19:
			await get_tree().physics_frame
			flow.resolve(start + (frame + 1) / 60.0)
		check((bird.position.x - curb) * direction > 0, "knockback crosses the curb")
		if passing:
			check(bird.health.current_health == after_attack - Traffic.Flow.PIGEON_DAMAGE, "car hits during attack protection")
			check(bird.stun_remaining > 1.8 and bird.velocity.x * direction < 0, "car reverses shove and stuns")
		else:
			check(bird.health.current_health == after_attack and bird.stun_remaining == 0, "empty lane does not hit")
			await frames(65)
			check((bird.position.x - curb) * direction < 0, "bird escapes back to original sidewalk")

func _vehicle_kill_credit(flow: Traffic.Flow, actor: PlayerActor, diver: EnemyAgent, bruiser: EnemyAgent) -> void:
	const PUSHER := &"player_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
	GameSession.attach_player(42, PUSHER)
	var other := PlayerActor.new()
	other.peer_id = 42
	var kills: Array[GameplayEvent] = []
	var capture := func(event: GameplayEvent) -> void:
		if event.type == QuestObjectiveDefinition.ObjectiveType.KILL_ENEMY:
			kills.append(event)
	GameSession.subscribe_gameplay_events(capture)
	var session := GameSession.adventure.active_session
	var before: int = session.enemy_kills.get(&"pigeon_diver", 0)
	flow.resolve(0)
	diver.position.x = Traffic.Flow.SIDEWALK_WIDTH - 40.0
	diver.depth = 0.0
	diver.health.current_health = Traffic.Flow.PIGEON_DAMAGE + 2.0
	flow.resolve(Traffic.Flow.WALK)
	check(diver.hurtbox.receive_hit(DamageContext.new(1, &"physical", other, &"player", Vector2(120, -40))), "second player pushes")
	await frames(25)
	# A different player tags the airborne bird before the car reaches it.
	check(diver.hurtbox.receive_hit(DamageContext.new(1, &"physical", actor, &"player")), "later non-push hit")
	flow.resolve(Traffic.Flow.WALK + 2.0)
	await frames(40)
	check(kills.size() == 1 and kills[0].actor_player_id == PUSHER and kills[0].target_id == &"pigeon_diver", "only pusher receives vehicle kill")
	check(session.enemy_kills.get(&"pigeon_diver", 0) == before + 1, "one expedition kill")
	var owner := GameSession.get_achievement_system().state_for(PUSHER)
	var local := GameSession.get_achievement_system().state_for(GameSession.get_local_player_id())
	check(owner.is_unlocked(&"jaywalking") and not local.is_unlocked(&"jaywalking"), "only pusher earns jaywalking")
	var snapshot := AchievementStateSnapshot.from_state(PUSHER, owner)
	var mirror := AchievementStateSnapshot.from_payload(snapshot.to_payload(), PUSHER)
	check(mirror.error_message.is_empty() and mirror.to_state().is_unlocked(&"jaywalking"), "traffic unlock survives owner snapshot")
	# The bruiser returned after its previous shove. A later accident has no killer.
	flow.resolve(0)
	bruiser.position.x = 1100
	bruiser.health.current_health = 1.0
	flow.resolve(Traffic.Flow.WALK + 2.0)
	await frames(40)
	check(not is_instance_valid(bruiser) and kills.size() == 1, "no stale credit after reaching safety")
	check(not local.is_unlocked(&"jaywalking"), "unrelated accident cannot unlock jaywalking")
	GameSession.unsubscribe_gameplay_events(capture)
	other.free()
	GameSession.detach_player(42)
