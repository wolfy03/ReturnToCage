extends RefCounted
## P7: protocol v24 perk messages are validated as a whole.

const OWNER: StringName = &"player_11111111111111111111111111111111"
const OTHER: StringName = &"player_22222222222222222222222222222222"

func run(t: Node) -> void:
	t.assert_equal(NetworkProtocol.VERSION, 27, "perk messages travel unchanged in protocol v27")
	_test_intent(t)
	_test_result(t)
	_test_state(t)
	_test_skill_state_revision(t)

func _intent() -> PerkPurchaseIntent:
	return PerkPurchaseIntent.make(&"perk_plumage", 0, 3, 7, "1766280000.5-42", 2, &"settlement", 4)

func _test_intent(t: Node) -> void:
	var good := _intent()
	var parsed := PerkPurchaseIntent.from_payload(good.to_payload())
	t.assert_equal([parsed.error_message, parsed.to_payload()], ["", good.to_payload()], "an intent survives the round trip")
	t.assert_true(not good.to_payload().has("player_id") and not good.to_payload().has("cost"), "an intent names no player or cost")
	var cases := {
		"not a dictionary": [], "empty perk": {"perk_id": ""}, "upper-case perk": {"perk_id": "Perk_A"}, "long perk": {"perk_id": "p".repeat(65)},
		"perk as number": {"perk_id": 3}, "negative rank": {"expected_rank": -1}, "negative revision": {"expected_revision": -1},
		"text sequence": {"sequence": "7"}, "sequence 0": {"sequence": 0}, "connection 0": {"connection": 0},
		"bad world": {"world_id": "Bad"}, "negative world revision": {"world_revision": -1}, "empty session": {"session_id": ""},
		"extra player field": {"player_id": String(OWNER)}, "extra cost field": {"cost": 0},
	}
	for name in cases:
		var payload: Variant = cases[name]
		if payload is Dictionary:
			var merged := good.to_payload()
			merged.merge(payload, true)
			payload = merged
		t.assert_true(not PerkPurchaseIntent.from_payload(payload).error_message.is_empty(), "an intent is refused: %s" % name)
	var broken := good.to_payload()
	broken.perk_id = "BAD"
	t.assert_equal(PerkPurchaseIntent.from_payload(broken).sequence, 7, "a malformed intent still reports its sequence")

func _test_result(t: Node) -> void:
	var good := PerkPurchaseResult.make(7, &"perk_plumage", &"no_points", 3)
	var parsed := PerkPurchaseResult.from_payload(good.to_payload())
	t.assert_equal([parsed.error_message, parsed.to_payload(), parsed.success()], ["", good.to_payload(), false], "a result survives the round trip")
	t.assert_true(PerkPurchaseResult.from_payload(PerkPurchaseResult.make(1, &"", &"invalid", 0).to_payload()).error_message.is_empty(),
		"an invalid answer without a perk is well formed")
	for code in PerkPurchaseResult.CODES:
		t.assert_true(PerkPurchaseResult.from_payload(PerkPurchaseResult.make(1, &"perk_guard", StringName(code), 1).to_payload()).error_message.is_empty(),
			"code %s is accepted" % code)
	var cases := {"unknown code": {"code": "granted"}, "sequence 0": {"sequence": 0}, "negative revision": {"revision": -1},
		"code as number": {"code": 0}, "extra field": {"available": 3}}
	for name in cases:
		var payload := good.to_payload()
		payload.merge(cases[name], true)
		t.assert_true(not PerkPurchaseResult.from_payload(payload).error_message.is_empty(), "a result is refused: %s" % name)

func _state() -> Dictionary:
	return {
		"session_id": "1766280000.5-42", "player_id": String(OWNER), "connection": 2, "revision": 5, "perk_revision": 3,
		"total_points": 3, "available_points": 0,
		"ranks": [{"perk_id": "perk_first_breath", "rank": 1}, {"perk_id": "perk_guard", "rank": 1}, {"perk_id": "perk_plumage", "rank": 1}],
	}

func _test_state(t: Node) -> void:
	var parsed := PerkStateSnapshot.from_payload(_state(), ContentRegistry, OWNER)
	t.assert_equal([parsed.error_message, parsed.to_payload()], ["", _state()], "a complete owner perk state round-trips")
	var empty := _state()
	empty.ranks = []
	empty.available_points = 3
	t.assert_equal(PerkStateSnapshot.from_payload(empty, ContentRegistry, OWNER).error_message, "", "an empty rank list is a complete state")
	t.assert_true(not PerkStateSnapshot.from_payload(_state(), ContentRegistry, OTHER).error_message.is_empty(), "another owner's state is refused")
	var cases := {
		"unknown perk": func(d: Dictionary) -> void: d.ranks[0].perk_id = "perk_missing",
		"duplicate perk": func(d: Dictionary) -> void: d.ranks.append({"perk_id": "perk_guard", "rank": 1}),
		"rank above max": func(d: Dictionary) -> void: d.ranks[0].rank = 2,
		"rank 0": func(d: Dictionary) -> void: d.ranks[0].rank = 0,
		"fractional rank": func(d: Dictionary) -> void: d.ranks[0].rank = 1.5,
		"missing prerequisite": func(d: Dictionary) -> void: (d.ranks as Array).remove_at(2),
		"points do not add up": func(d: Dictionary) -> void: d.available_points = 1,
		"overspent": func(d: Dictionary) -> void:
			d.total_points = 2
			d.available_points = -1,
		"total above the maximum": func(d: Dictionary) -> void:
			d.total_points = 7
			d.available_points = 4,
		"revision 0": func(d: Dictionary) -> void: d.revision = 0,
		"negative perk revision": func(d: Dictionary) -> void: d.perk_revision = -1,
		"connection 0": func(d: Dictionary) -> void: d.connection = 0,
		"rank record extra field": func(d: Dictionary) -> void: d.ranks[0]["cost"] = 1,
		"extra field": func(d: Dictionary) -> void: d["skills"] = [],
		"ranks not a list": func(d: Dictionary) -> void: d.ranks = {},
	}
	for name in cases:
		var payload := _state()
		cases[name].call(payload)
		t.assert_true(not PerkStateSnapshot.from_payload(payload, ContentRegistry, OWNER).error_message.is_empty(), "an owner perk state is refused: %s" % name)

func _test_skill_state_revision(t: Node) -> void:
	var payload := {
		"session_id": "s", "player_id": String(OWNER), "connection": 1, "revision": 1, "perk_revision": 4,
		"slots": [
			{"slot": 1, "skill_id": "skill_sprint", "stamina_cost": 15.0, "granted": true, "cooldown": 0.0, "effect": 0.0},
			{"slot": 2, "skill_id": "skill_guard", "stamina_cost": 25.0, "granted": true, "cooldown": 0.0, "effect": 0.0},
			{"slot": 3, "skill_id": "skill_fireball", "stamina_cost": 0.0, "granted": true, "cooldown": 0.0, "effect": 0.0},
			{"slot": 4, "skill_id": "skill_heal", "stamina_cost": 0.0, "granted": true, "cooldown": 0.0, "effect": 0.0},
		],
	}
	t.assert_equal(PlayerSkillStateSnapshot.from_payload(payload, ContentRegistry, OWNER).perk_revision, 4, "the skill owner state carries its perk revision")
	payload.erase("perk_revision")
	t.assert_true(not PlayerSkillStateSnapshot.from_payload(payload, ContentRegistry, OWNER).error_message.is_empty(), "a v23-shaped skill state is refused")
