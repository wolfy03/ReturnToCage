extends RefCounted

const SPRINT: StringName = &"skill_sprint"
const GUARD: StringName = &"skill_guard"

func run(t: Node) -> void:
	_test_start_and_tick(t)
	_test_restart_policy(t)
	_test_expiry_once(t)
	_test_invalid_input(t)
	_test_reset(t)
	_test_mutation_guard(t)
	_test_listener_restart(t)

func _watch(state: SkillState) -> Dictionary:
	var events := {"started": [], "finished": []}
	state.cooldown_started.connect(func(skill_id: StringName, seconds: float) -> void: (events["started"] as Array).append([skill_id, seconds]))
	state.cooldown_finished.connect(func(skill_id: StringName) -> void: (events["finished"] as Array).append(skill_id))
	return events

func _test_start_and_tick(t: Node) -> void:
	var state := SkillState.new()
	var events := _watch(state)
	t.assert_equal(state.remaining(SPRINT), 0.0, "an unused skill has no cooldown")
	t.assert_true(state.start(SPRINT, 12.0), "a ready skill starts its cooldown")
	t.assert_equal(events["started"], [[SPRINT, 12.0]], "start emits cooldown_started once with its length")
	state.tick(4.0)
	t.assert_equal(state.remaining(SPRINT), 8.0, "tick reduces the remaining time")
	t.assert_true(state.start(GUARD, 18.0), "another skill starts independently")
	state.tick(1.0)
	t.assert_equal([state.remaining(SPRINT), state.remaining(GUARD)], [7.0, 17.0], "each skill keeps its own remaining time")
	t.assert_equal(state.active_skill_ids(), [GUARD, SPRINT] as Array[StringName], "active IDs are listed in ID order")
	t.assert_true(state.is_cooling_down(SPRINT) and not state.is_cooling_down(&"skill_unknown"), "cooling-down query is per ID")
	t.assert_equal(events["finished"], [], "no expiry before reaching zero")

func _test_restart_policy(t: Node) -> void:
	var state := SkillState.new()
	var events := _watch(state)
	state.start(SPRINT, 12.0)
	state.tick(4.0)
	t.assert_true(not state.start(SPRINT, 12.0), "restart while cooling down is rejected")
	t.assert_true(not state.start(SPRINT, 2.0), "a shorter restart cannot shorten the cooldown")
	t.assert_equal(state.remaining(SPRINT), 8.0, "rejected restarts keep the remaining time")
	t.assert_equal((events["started"] as Array).size(), 1, "rejected restarts emit nothing")
	state.tick(8.0)
	t.assert_true(state.start(SPRINT, 12.0), "the skill can start again after expiry")
	t.assert_equal((events["started"] as Array).size(), 2, "the new start emits once")

func _test_expiry_once(t: Node) -> void:
	var state := SkillState.new()
	var events := _watch(state)
	state.start(SPRINT, 12.0)
	state.start(GUARD, 18.0)
	state.tick(12.0)
	t.assert_equal(events["finished"], [SPRINT], "exactly reaching zero expires once")
	t.assert_true(not state.is_cooling_down(SPRINT) and state.remaining(SPRINT) == 0.0, "an expired entry is removed")
	state.tick(1000.0)
	t.assert_equal(events["finished"], [SPRINT, GUARD], "a large delta past zero expires once")
	state.tick(5.0)
	state.tick(1000.0)
	t.assert_equal(events["finished"], [SPRINT, GUARD], "ticking after expiry emits nothing more")
	t.assert_equal(state.active_skill_ids(), [] as Array[StringName], "no entry stays behind")

func _test_invalid_input(t: Node) -> void:
	var state := SkillState.new()
	var events := _watch(state)
	for seconds in [0.0, -1.0, NAN, INF, -INF]:
		t.assert_true(not state.start(SPRINT, seconds), "start rejects %s seconds" % seconds)
	t.assert_true(not state.start(&"", 5.0), "start rejects an empty skill ID")
	t.assert_equal([state.active_skill_ids(), events["started"]], [[] as Array[StringName], []], "rejected starts leave no entry or signal")
	state.start(SPRINT, 12.0)
	for delta in [-5.0, 0.0, NAN, INF, -INF]:
		state.tick(delta)
	t.assert_equal(state.remaining(SPRINT), 12.0, "negative, zero and non-finite deltas never add or remove time")
	t.assert_equal(events["finished"], [], "invalid deltas never expire a cooldown")

func _test_reset(t: Node) -> void:
	var state := SkillState.new()
	var events := _watch(state)
	state.start(SPRINT, 12.0)
	state.start(GUARD, 18.0)
	state.reset()
	t.assert_equal([state.remaining(SPRINT), state.remaining(GUARD)], [0.0, 0.0], "reset clears every cooldown")
	t.assert_equal(events["finished"], [], "reset is not an expiry")
	t.assert_true(state.start(SPRINT, 12.0), "a cleared skill can start again")

func _test_mutation_guard(t: Node) -> void:
	var allowed := {"value": true}
	var state := SkillState.new(func() -> bool: return allowed["value"])
	var events := _watch(state)
	state.start(SPRINT, 12.0)
	allowed["value"] = false
	state.tick(100.0)
	t.assert_equal(state.remaining(SPRINT), 12.0, "a mirror without authority cannot run time")
	t.assert_equal(events["finished"], [], "a mirror without authority cannot announce expiry")
	t.assert_true(not state.start(GUARD, 18.0), "a mirror without authority cannot start a cooldown")
	allowed["value"] = true
	state.tick(12.0)
	t.assert_equal(events["finished"], [SPRINT], "authority resumes the same cooldown")

	var player := PlayerState.new(Callable(ContentRegistry, "get_item"), func() -> bool: return allowed["value"])
	allowed["value"] = false
	t.assert_true(not player.skills.start(SPRINT, 12.0), "PlayerState shares its authority guard with skills")
	allowed["value"] = true
	t.assert_true(player.skills.start(SPRINT, 12.0), "PlayerState skills mutate under authority")
	var start := GameSession.get_start_definition(false)
	t.assert_true(start != null, "start definition resolves for reset")
	if start != null:
		player.reset(start, ContentRegistry)
		t.assert_equal(player.skills.remaining(SPRINT), 0.0, "PlayerState.reset clears cooldowns")
		player.skills.start(SPRINT, 12.0)
		player.restore(player.to_save_dict(), start)
		t.assert_equal(player.skills.remaining(SPRINT), 0.0, "PlayerState.restore never inherits earlier cooldowns")

func _test_listener_restart(t: Node) -> void:
	var state := SkillState.new()
	var events := _watch(state)
	state.start(GUARD, 2.0)
	state.start(SPRINT, 1.0)
	# GUARD sorts first; its listener restarts SPRINT, which expired in the same tick.
	var restart := func(skill_id: StringName) -> void:
		if skill_id == GUARD:
			state.start(SPRINT, 12.0)
	state.cooldown_finished.connect(restart)
	state.tick(5.0)
	# The listener captures the state: disconnect it so the pair is not a cycle.
	state.cooldown_finished.disconnect(restart)
	t.assert_equal(events["finished"], [GUARD], "a restart by an earlier listener supersedes the same-tick expiry")
	t.assert_equal(state.remaining(SPRINT), 12.0, "the restarted cooldown is untouched by the old tick")
