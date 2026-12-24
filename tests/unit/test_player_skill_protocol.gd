extends RefCounted
## S7: the protocol v23 skill messages. Every payload is checked as a whole;
## a malformed one is refused before anything uses it, and nothing in a
## presentation event carries another player's private state.

const OWNER: StringName = &"player_11111111111111111111111111111111"
const OTHER: StringName = &"player_22222222222222222222222222222222"

func run(t: Node) -> void:
	t.assert_true(NetworkProtocol.VERSION >= 23, "skill messages travel in protocol v23 and later")
	_test_command(t)
	_test_result(t)
	_test_state(t)
	_test_presentation(t)
	_test_network_manager_rejects(t)

func _command() -> PlayerSkillCommand:
	return PlayerSkillCommand.make(1, 5, "1766280000.5-42", 3, &"settlement", 2, 4)

func _test_command(t: Node) -> void:
	var good := _command()
	var round_trip := PlayerSkillCommand.from_payload(good.to_payload())
	t.assert_equal([round_trip.error_message, round_trip.to_payload()], ["", good.to_payload()], "a command survives the round trip")
	t.assert_true(round_trip.is_valid_after(4) and not round_trip.is_valid_after(5), "a command must move the sequence forward")
	t.assert_equal(PlayerSkillCommand.make(2, 1, "s", 1, &"adventure:sewer_region", 0, 0).to_payload().world_id, "adventure:sewer_region",
		"an adventure world ID is allowed")
	var cases := {
		"not a dictionary": [],
		"slot 0": {"slot": 0}, "slot 5": {"slot": 5}, "slot as float": {"slot": 1.0},
		"text sequence": {"sequence": "5"}, "sequence 0": {"sequence": 0}, "huge sequence": {"sequence": 0x80000000},
		"empty session": {"session_id": ""}, "long session": {"session_id": "x".repeat(65)}, "session as number": {"session_id": 7},
		"connection 0": {"connection": 0}, "negative revision": {"world_revision": -1}, "negative life": {"life_id": -1},
		"empty world": {"world_id": ""}, "upper-case world": {"world_id": "Settlement"}, "long world": {"world_id": "a".repeat(65)},
		"extra cost field": {"stamina_cost": 0.0}, "extra perk field": {"perks": []},
	}
	for name in cases:
		var raw: Variant = cases[name]
		var payload: Variant = raw
		if raw is Dictionary:
			payload = good.to_payload()
			payload.merge(raw, true)
		var parsed := PlayerSkillCommand.from_payload(payload)
		t.assert_true(not parsed.error_message.is_empty(), "a command is refused: %s" % name)
	var missing := good.to_payload()
	missing.erase("life_id")
	t.assert_true(not PlayerSkillCommand.from_payload(missing).error_message.is_empty(), "a command without its life is refused")
	var broken := good.to_payload()
	broken.slot = 9
	t.assert_equal(PlayerSkillCommand.from_payload(broken).sequence, 5, "a malformed command still reports its sequence to be consumed")

func _test_result(t: Node) -> void:
	var good := PlayerSkillResult.from_use(5, SkillUseResult.make(SkillUseResult.Code.COOLDOWN, 1, &"skill_sprint", 20.0))
	var round_trip := PlayerSkillResult.from_payload(good.to_payload(), ContentRegistry)
	t.assert_equal([round_trip.error_message, round_trip.to_payload()], ["", good.to_payload()], "a result survives the round trip")
	t.assert_equal(round_trip.to_use_result().code, SkillUseResult.Code.COOLDOWN, "a result converts back to the typed code")
	var invalid_slot := PlayerSkillResult.from_use(6, SkillUseResult.make(SkillUseResult.Code.INVALID_SLOT, 5))
	t.assert_equal(PlayerSkillResult.from_payload(invalid_slot.to_payload(), ContentRegistry).error_message, "", "an invalid-slot answer is well formed")
	var cases := {
		"unknown code": {"code": 99}, "negative code": {"code": -1}, "code as text": {"code": "OK"},
		"wrong skill for slot": {"skill_id": "skill_guard"}, "NaN cost": {"stamina_cost": NAN}, "negative cost": {"stamina_cost": -1.0},
		"infinite cost": {"stamina_cost": INF}, "sequence 0": {"sequence": 0}, "extra field": {"effect": 4.0},
	}
	for name in cases:
		var payload := good.to_payload()
		payload.merge(cases[name], true)
		t.assert_true(not PlayerSkillResult.from_payload(payload, ContentRegistry).error_message.is_empty(), "a result is refused: %s" % name)

func _state_payload() -> Dictionary:
	return {
		"session_id": "1766280000.5-42", "player_id": String(OWNER), "connection": 3, "revision": 7, "perk_revision": 0,
		"slots": [
			{"slot": 1, "skill_id": "skill_sprint", "stamina_cost": 20.0, "granted": true, "cooldown": 8.0, "effect": 0.0},
			{"slot": 2, "skill_id": "skill_guard", "stamina_cost": 25.0, "granted": false, "cooldown": 0.0, "effect": 0.0},
			{"slot": 3, "skill_id": "skill_fireball", "stamina_cost": 0.0, "granted": true, "cooldown": 0.0, "effect": 0.0},
			{"slot": 4, "skill_id": "skill_heal", "stamina_cost": 0.0, "granted": true, "cooldown": 0.0, "effect": 0.0},
		],
	}

func _test_state(t: Node) -> void:
	var parsed := PlayerSkillStateSnapshot.from_payload(_state_payload(), ContentRegistry, OWNER)
	t.assert_equal(parsed.error_message, "", "a complete owner state is accepted")
	t.assert_equal(parsed.to_payload(), _state_payload(), "the owner state survives the round trip")
	t.assert_equal([parsed.slots[1].cooldown, parsed.slots[2].granted], [8.0, false], "slot values are kept")
	t.assert_true(not PlayerSkillStateSnapshot.from_payload(_state_payload(), ContentRegistry, OTHER).error_message.is_empty(),
		"another player's state is refused")
	t.assert_true(not PlayerSkillStateSnapshot.from_payload(_state_payload(), ContentRegistry, &"").error_message.is_empty(),
		"a state without an expected owner is refused")
	var slot_cases := {
		"missing slot": func(d: Dictionary) -> void: (d.slots as Array).remove_at(1),
		"duplicate slot": func(d: Dictionary) -> void: d.slots[1] = (d.slots[0] as Dictionary).duplicate(),
		"extra slot": func(d: Dictionary) -> void: (d.slots as Array).append({"slot": 3, "skill_id": "skill_sprint", "stamina_cost": 1.0, "granted": true, "cooldown": 0.0, "effect": 0.0}),
		"slot out of range": func(d: Dictionary) -> void: d.slots[1].slot = 5,
		"Heal cannot buff": func(d: Dictionary) -> void: d.slots[3].effect = 1.0,
		"Heal cooldown out of range": func(d: Dictionary) -> void: d.slots[3].cooldown = 6.1,
		"projectile cannot buff": func(d: Dictionary) -> void: d.slots[2].effect = 1.0,
		"wrong skill": func(d: Dictionary) -> void: d.slots[0].skill_id = "skill_guard",
		"negative cooldown": func(d: Dictionary) -> void: d.slots[0].cooldown = -1.0,
		"NaN cooldown": func(d: Dictionary) -> void: d.slots[0].cooldown = NAN,
		"infinite effect": func(d: Dictionary) -> void: d.slots[0].effect = INF,
		"cooldown above the definition": func(d: Dictionary) -> void: d.slots[0].cooldown = 12.5,
		"effect above its duration": func(d: Dictionary) -> void: d.slots[0].effect = 4.5,
		"effect longer than cooldown": func(d: Dictionary) -> void:
			d.slots[0].effect = 3.0
			d.slots[0].cooldown = 2.0,
		"negative cost": func(d: Dictionary) -> void: d.slots[0].stamina_cost = -5.0,
		"granted as number": func(d: Dictionary) -> void: d.slots[0].granted = 1,
		"slot not a dictionary": func(d: Dictionary) -> void: d.slots[0] = [],
		"slots not a list": func(d: Dictionary) -> void: d.slots = {},
		"revision 0": func(d: Dictionary) -> void: d.revision = 0,
		"connection 0": func(d: Dictionary) -> void: d.connection = 0,
		"empty session": func(d: Dictionary) -> void: d.session_id = "",
		"extra field": func(d: Dictionary) -> void: d["peer_id"] = 42,
		"slot extra field": func(d: Dictionary) -> void: d.slots[0]["owner"] = "x",
	}
	for name in slot_cases:
		var payload := _state_payload()
		slot_cases[name].call(payload)
		t.assert_true(not PlayerSkillStateSnapshot.from_payload(payload, ContentRegistry, OWNER).error_message.is_empty(),
			"an owner state is refused: %s" % name)

	# capture() reads the live model without changing it.
	NetworkManager.leave_game()
	GameSession.start_new_game()
	var state := GameSession.player
	state.skills.start(&"skill_sprint", 12.0)
	var before := GameSession.export_persistent_state()
	var captured := PlayerSkillStateSnapshot.capture(GameSession.session_id, GameSession.get_local_player_id(), 1, 1, state,
		Callable(GameSession, "resolve_skill_access"), ContentRegistry)
	t.assert_equal(GameSession.export_persistent_state(), before, "capturing the owner state changes nothing")
	var reparsed := PlayerSkillStateSnapshot.from_payload(captured.to_payload(), ContentRegistry, GameSession.get_local_player_id())
	t.assert_equal(reparsed.error_message, "", "a captured state is valid on the wire")
	t.assert_equal([reparsed.slots[1].cooldown, reparsed.slots[1].granted, reparsed.slots[2].granted, reparsed.slots[2].stamina_cost],
		[12.0, true, false, 25.0], "a captured state carries the owner's cooldown, access and cost")
	GameSession.start_new_game()

func _test_presentation(t: Node) -> void:
	var shot := PlayerSkillPresentation.make(&"settlement", 2, 42, &"skill_fireball", 7)
	shot.origin = Vector2(145, 515)
	shot.depth = -108.0
	shot.facing = -1.0
	var mapped := PlayerSkillPresentation.from_payload(shot.to_payload(), ContentRegistry)
	t.assert_true(mapped.error_message.is_empty() and mapped.origin == shot.origin and mapped.depth == shot.depth and mapped.facing == -1.0, "the host supplies the launch pose")
	var missing := shot.to_payload()
	missing.erase("depth")
	t.assert_true(not PlayerSkillPresentation.from_payload(missing, ContentRegistry).error_message.is_empty(), "v31 shot lacks launch depth")
	for invalid in [null, 0, "1", NAN, INF, GroundSpace.BACK - 1.0, GroundSpace.FRONT + 1.0]:
		var malformed := shot.to_payload()
		malformed.depth = invalid
		t.assert_true(not PlayerSkillPresentation.from_payload(malformed, ContentRegistry).error_message.is_empty(), "invalid fireball depth")
	shot.facing = 0.0
	t.assert_true(not PlayerSkillPresentation.from_payload(shot.to_payload(), ContentRegistry).error_message.is_empty(), "a projectile requires a launch pose")
	var good := PlayerSkillPresentation.make(&"adventure:sewer_region", 3, 42, &"skill_sprint", 9)
	var parsed := PlayerSkillPresentation.from_payload(good.to_payload(), ContentRegistry)
	t.assert_equal([parsed.error_message, parsed.to_payload()], ["", good.to_payload()], "a presentation survives the round trip")
	t.assert_equal(good.to_payload().keys().size(), 5, "a presentation carries only world, user, skill and a number")
	for key in ["stamina_cost", "cooldown", "effect", "player_id", "granted"]:
		t.assert_true(not good.to_payload().has(key), "a presentation never carries %s" % key)
	var cases := {
		"unknown skill": {"skill_id": "berry"}, "peer 0": {"peer_id": 0}, "sequence 0": {"sequence": 0},
		"negative revision": {"world_revision": -1}, "bad world": {"world_id": "Bad World"}, "private field": {"cooldown": 8.0},
		"non-projectile depth": {"depth": 0.0},
	}
	for name in cases:
		var payload := good.to_payload()
		payload.merge(cases[name], true)
		t.assert_true(not PlayerSkillPresentation.from_payload(payload, ContentRegistry).error_message.is_empty(), "a presentation is refused: %s" % name)

## The receive side refuses malformed packets without emitting anything.
func _test_network_manager_rejects(t: Node) -> void:
	NetworkManager.leave_game()
	var seen := [0]
	var count := func(_value: Variant) -> void: seen[0] += 1
	NetworkManager.player_skill_result_received.connect(count)
	NetworkManager.player_skill_state_received.connect(count)
	NetworkManager.player_skill_presented_received.connect(count)
	# Offline: not a client session, so even well-formed packets are ignored.
	NetworkManager._receive_player_skill_result({"sequence": 1, "slot": 1, "code": 0, "skill_id": "skill_sprint", "stamina_cost": 20.0})
	NetworkManager._receive_player_skill_state(_state_payload())
	NetworkManager._receive_player_skill_presented(PlayerSkillPresentation.make(&"settlement", 1, 42, &"skill_sprint", 1).to_payload())
	t.assert_equal(seen[0], 0, "skill packets are ignored outside a client session")
	t.assert_true(not NetworkManager.submit_player_skill(_command()), "an offline peer sends no skill request")
	t.assert_true(not NetworkManager.send_player_skill_result(42, PlayerSkillResult.from_use(1, SkillUseResult.make(SkillUseResult.Code.OK, 1, &"skill_sprint", 20.0))),
		"a non-host sends no skill result")
	NetworkManager.player_skill_result_received.disconnect(count)
	NetworkManager.player_skill_state_received.disconnect(count)
	NetworkManager.player_skill_presented_received.disconnect(count)
