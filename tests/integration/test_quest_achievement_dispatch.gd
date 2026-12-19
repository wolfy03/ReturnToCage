extends RefCounted
## STEP 3-4: extended QuestSystem and AchievementSystem on the live STEP 2.1
## dispatcher of an offline GameSession. Since STEP 5-2 the shipped session runs
## extended rules and registers its own achievement consumer; these cases detach
## that consumer and register a fixture one (with a fixed clock and fixture
## definitions) so every count below has exactly one writer. Each case ends
## with start_new_game(), which installs the shipped consumer again.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const STAT := AchievementConditionDefinition.Kind.STAT_THRESHOLD
const OCCURRED := AchievementConditionDefinition.Kind.EVENT_OCCURRED
const P := GameplayEventDispatch.Phase

var _ids: Array[StringName] = []

func run(t: Node) -> void:
	var shipped := F.set_aside_achievements()
	_test_phase_boundaries(t)
	_test_lifecycle_inside_drain(t)
	_test_scenario_five(t)
	_test_scenario_nine(t)
	_test_boss_facts(t)
	_test_fifo_with_reentry(t)
	_test_no_op_revisions(t)
	_test_reward_reentry_while_publishing(t)
	_test_registration_and_reset(t)
	_test_shipped_path_derives_completion(t)
	F.put_back(shipped)
	GameSession.start_new_game()

func _session(definitions: Array[ContentDefinition]) -> AchievementSystem:
	GameSession.start_new_game()
	_detach_shipped()
	for definition in definitions:
		ContentRegistry._definitions[definition.id] = definition
		_ids.append(definition.id)
	GameSession._quest_system = QuestSystem.new(GameSession.progression, GameSession.settlement, ContentRegistry,
		Callable(GameSession, "get_player_state_by_player_id"), true)
	return AchievementSystem.new(GameSession.progression, ContentRegistry, Callable(GameSession, "get_player_state_by_player_id"),
		func() -> int: return 1_800_000_000)

func _detach_shipped() -> void:
	GameSession.unregister_gameplay_state_consumer(Callable(GameSession.get_achievement_system(), "apply_gameplay_event"))

func _register(system: AchievementSystem) -> bool:
	return GameSession.register_gameplay_state_consumer(Callable(system, "apply_gameplay_event"), Callable(system, "publish_changes"))

func _end() -> void:
	for id in _ids:
		ContentRegistry._definitions.erase(id)
	_ids.clear()
	GameSession.start_new_game()

func _local() -> StringName:
	return GameSession.get_local_player_id()

func _stat(type: int, target: StringName) -> int:
	var record := GameSession.progression.get_personal_progression(_local()).achievements
	return record.stat(AchievementConditionDefinition.make_key(type, target)) if record != null else 0

func _phase() -> int:
	return GameSession._gameplay_events.phase

func _quest(id: StringName, objective_id: StringName, type: int, target: StringName, amount: int = 1,
		scope: QuestDefinition.Scope = QuestDefinition.Scope.PARTY) -> QuestDefinition:
	return F.quest(id, [F.objective(objective_id, type, target, amount)], scope)

func _test_phase_boundaries(t: Node) -> void:
	var quest := _quest(&"test_dispatch_party", &"collect_berry", T.COLLECT_ITEM, &"berry")
	var berry := F.achievement(&"test_first_berry", [F.condition(&"berry", OCCURRED, T.COLLECT_ITEM, &"berry")])
	var finisher := F.achievement(&"test_quest_finisher", [F.condition(&"done", OCCURRED, T.COMPLETE_QUEST, quest.id)])
	var achievements := _session([quest, berry, finisher])
	GameSession.start_quest(quest.id)
	var state: QuestState = GameSession.get_shared_quest_states()[quest.id]
	var log: Array = []
	var before := func(event: GameplayEvent) -> void:
		log.append(["before", event.type, _phase(), GameSession.has_pending_gameplay_events(), GameSession.can_read_committed_gameplay_state(),
			state.completed, _stat(T.COLLECT_ITEM, &"berry"), GameSession.export_persistent_state().is_empty()])
	var after := func(event: GameplayEvent) -> void:
		log.append(["after", event.type, _stat(T.COLLECT_ITEM, &"berry"), _stat(T.COMPLETE_QUEST, quest.id)])
	t.assert_true(GameSession.register_gameplay_state_consumer(before), "probe before the achievement consumer")
	t.assert_true(_register(achievements), "achievement consumer with its publisher")
	t.assert_true(GameSession.register_gameplay_state_consumer(after), "probe after it")
	achievements.achievement_unlocked.connect(func(_player: StringName, id: StringName, _cause: int) -> void:
		log.append(["unlocked", id, _phase(), GameSession.has_pending_gameplay_events()]))
	var facts: Array[GameplayEvent] = []
	GameSession.subscribe_gameplay_events(func(event: GameplayEvent) -> void:
		facts.append(event)
		log.append(["observer", event.type, _phase(), GameSession.has_pending_gameplay_events(), GameSession.can_read_committed_gameplay_state(),
			SaveManager.can_save().message]))
	var original := GameplayEvent.collect_item(_local(), &"berry", 1)
	GameSession.report_gameplay_event(original)

	t.assert_equal(log[0], ["before", T.COLLECT_ITEM, P.APPLYING, false, false, true, 0, true],
		"APPLYING: the quest is already applied, achievements are not yet, export refuses")
	t.assert_equal(log[1], ["after", T.COLLECT_ITEM, 1, 0], "the achievement consumer applied before the next consumer")
	t.assert_equal(log[2], ["unlocked", berry.id, P.PUBLISHING, true], "unlock is published in PUBLISHING while the derived fact waits")
	t.assert_equal(log[3].slice(0, 5), ["observer", T.COLLECT_ITEM, P.OBSERVING, true, false], "observers read the original while the derived fact is queued")
	t.assert_equal(log[4].slice(0, 3), ["before", T.COMPLETE_QUEST, P.APPLYING], "the derived COMPLETE_QUEST runs after the original, through FIFO")
	t.assert_equal(log[5], ["after", T.COMPLETE_QUEST, 1, 1], "the completion fact reaches the achievement record")
	t.assert_equal(log[6], ["unlocked", finisher.id, P.PUBLISHING, false], "the completion achievement unlocks with nothing left queued")
	t.assert_equal(log[7].slice(0, 5), ["observer", T.COMPLETE_QUEST, P.OBSERVING, false, true], "the last observer reads fully committed state")
	t.assert_true(String(log[3][5]).contains("still being applied"), "saving waits while the derived fact is queued")
	t.assert_equal(String(log[7][5]), "", "once committed, Save v6 accepts the achievement record")
	t.assert_equal(log.size(), 8, "nothing else ran")
	var fact := facts[1]
	t.assert_equal([fact.derived, fact.domain_scope, fact.domain_owner, fact.run_id, fact.actor_player_id, fact.origin_source_id],
		[true, int(QuestDefinition.Scope.PARTY), &"", 1, _local(), original.source_id], "the shared completion fact carries its runtime domain context")
	t.assert_true(not GameSession.has_pending_gameplay_events() and _phase() == P.IDLE, "drained")
	_end()

func _test_lifecycle_inside_drain(t: Node) -> void:
	var achievements := _session([])
	var results: Array = []
	var extra := func(_event: GameplayEvent) -> void: pass
	var probe := func(_event: GameplayEvent) -> void:
		results.append([GameSession.start_new_game(), SaveManager.can_load().success,
			GameSession.register_gameplay_state_consumer(extra), GameSession.unregister_gameplay_state_consumer(Callable(achievements, "apply_gameplay_event"))])
	_register(achievements)
	GameSession.register_gameplay_state_consumer(probe)
	var progression := GameSession.progression
	GameSession.report_gameplay_event(GameplayEvent.collect_item(_local(), &"berry", 1))
	t.assert_equal(results, [[false, false, false, false]], "no session replacement, load, registration or removal while applying")
	t.assert_true(GameSession.progression == progression and _stat(T.COLLECT_ITEM, &"berry") == 1, "the live models were kept and updated once")
	_end()

## Scenario 5: statistics before the quest, then both.
func _test_scenario_five(t: Node) -> void:
	var hunt := _quest(&"test_beetle_hunt", &"kill_beetles", T.KILL_ENEMY, &"sewer_beetle", 5, QuestDefinition.Scope.PERSONAL)
	var ten := F.achievement(&"test_ten_beetles", [F.condition(&"beetles", STAT, T.KILL_ENEMY, &"sewer_beetle", 10)])
	var achievements := _session([hunt, ten])
	_register(achievements)
	for i in 7:
		GameSession.report_gameplay_event(GameplayEvent.kill_enemy(_local(), &"sewer_beetle"))
	t.assert_true(GameSession.start_quest(hunt.id, _local()), "kill quest accepted after seven kills")
	for i in 3:
		GameSession.report_gameplay_event(GameplayEvent.kill_enemy(_local(), &"sewer_beetle"))
	var quest_state: QuestState = GameSession.get_local_personal_quest_states()[hunt.id]
	t.assert_equal(quest_state.objective_progress(&"kill_beetles"), 3, "the quest counts only kills after acceptance")
	t.assert_equal(_stat(T.KILL_ENEMY, &"sewer_beetle"), 10, "the personal statistic counts all ten")
	t.assert_true(achievements.state_for(_local()).is_unlocked(ten.id), "the ten-kill achievement is unlocked")
	_end()

## Scenario 9: one event completes a PERSONAL and a shared quest; an ownerless
## completion gives no personal credit.
func _test_scenario_nine(t: Node) -> void:
	var personal := _quest(&"test_scrap_personal", &"collect_scrap", T.COLLECT_ITEM, &"rusty_scrap", 2, QuestDefinition.Scope.PERSONAL)
	var shared := _quest(&"test_scrap_shared", &"collect_scrap", T.COLLECT_ITEM, &"rusty_scrap", 2)
	var bench := _quest(&"test_bench_shared", &"upgrade_bench", T.UPGRADE_FACILITY, &"workbench")
	var achievements := _session([personal, shared, bench])
	_register(achievements)
	var facts: Array[GameplayEvent] = []
	GameSession.subscribe_gameplay_events(func(event: GameplayEvent) -> void:
		if event.derived:
			facts.append(event))
	GameSession.start_quest(personal.id, _local())
	GameSession.start_quest(shared.id)
	GameSession.start_quest(bench.id)
	GameSession.report_gameplay_event(GameplayEvent.collect_item(_local(), &"rusty_scrap", 2))
	var summary := facts.map(func(e: GameplayEvent) -> Array: return [e.type, e.target_id, e.domain_scope, e.domain_owner, e.actor_player_id, e.run_id])
	t.assert_true(summary.has([T.COMPLETE_QUEST, personal.id, int(QuestDefinition.Scope.PERSONAL), _local(), _local(), 1]), "PERSONAL completion fact belongs to its owner")
	t.assert_true(summary.has([T.COMPLETE_QUEST, shared.id, int(QuestDefinition.Scope.PARTY), &"", _local(), 1]), "shared completion fact is one shared fact credited to the finisher")
	t.assert_equal(facts.size(), 2, "exactly one fact per completed quest run")
	t.assert_equal([_stat(T.COMPLETE_QUEST, personal.id), _stat(T.COMPLETE_QUEST, shared.id), _stat(T.COMPLETE_QUEST, &"")], [1, 1, 2],
		"the finisher's statistics count each completion once")
	facts.clear()
	GameSession.report_quest_event(T.UPGRADE_FACILITY, &"workbench", 1, &"")
	t.assert_equal(facts.map(func(e: GameplayEvent) -> Array: return [e.type, e.target_id, e.actor_player_id]),
		[[T.COMPLETE_QUEST, bench.id, &""]], "an ownerless shared completion is still one shared fact")
	t.assert_equal(_stat(T.COMPLETE_QUEST, bench.id), 0, "and gives nobody personal credit")
	t.assert_equal(GameSession.get_shared_quest_states()[shared.id].completion_count, 1, "facts do not advance or re-complete quests")
	_end()

func _test_boss_facts(t: Node) -> void:
	var boss := (ContentRegistry.get_definition(&"sewer_beetle") as EnemyDefinition).duplicate() as EnemyDefinition
	boss.id = &"test_beetle_king"
	boss.is_boss = true
	var slayer := F.achievement(&"test_boss_slayer", [F.condition(&"any_boss", OCCURRED, T.DEFEAT_BOSS, &"", 1, true)])
	var achievements := _session([boss, slayer])
	_register(achievements)
	var seen: Array[GameplayEvent] = []
	GameSession.subscribe_gameplay_events(func(event: GameplayEvent) -> void: seen.append(event))
	var kill := GameplayEvent.kill_enemy(_local(), boss.id)
	GameSession.report_gameplay_event(kill)
	t.assert_equal(seen.map(func(e: GameplayEvent) -> int: return e.type), [T.KILL_ENEMY, T.DEFEAT_BOSS], "a boss kill is one kill fact and one boss fact")
	t.assert_equal([seen[1].origin_source_id, seen[1].actor_player_id, seen[1].target_id], [kill.source_id, _local(), boss.id], "the boss fact is linked to its kill")
	t.assert_equal([_stat(T.KILL_ENEMY, boss.id), _stat(T.DEFEAT_BOSS, boss.id)], [1, 1], "both statistics count once")
	t.assert_true(achievements.state_for(_local()).is_unlocked(slayer.id), "boss achievement unlocked")
	GameSession.report_gameplay_event(kill)
	GameSession.report_gameplay_event(seen[0])
	GameSession.report_gameplay_event(seen[1])
	t.assert_equal(seen.size(), 2, "the same death cannot be submitted again, nor any delivered copy")
	GameSession.report_gameplay_event(GameplayEvent.kill_enemy(_local(), &"sewer_beetle"))
	t.assert_equal(seen.map(func(e: GameplayEvent) -> int: return e.type), [T.KILL_ENEMY, T.DEFEAT_BOSS, T.KILL_ENEMY], "an ordinary kill derives no boss fact")
	GameSession.report_gameplay_event(GameplayEvent.kill_enemy(&"", boss.id))
	t.assert_equal([seen.size(), _stat(T.DEFEAT_BOSS, boss.id)], [3, 1], "an environment boss death derives nothing")
	_end()

func _test_fifo_with_reentry(t: Node) -> void:
	var quest := _quest(&"test_dispatch_fifo", &"collect_berry", T.COLLECT_ITEM, &"berry")
	var achievements := _session([quest])
	_register(achievements)
	GameSession.start_quest(quest.id)
	var order: Array = []
	var nested := [false]
	GameSession.subscribe_gameplay_events(func(event: GameplayEvent) -> void:
		order.append([event.type, event.target_id])
		if not nested[0]:
			nested[0] = true
			GameSession.report_gameplay_event(GameplayEvent.collect_item(_local(), &"water_drop", 1)))
	GameSession.report_gameplay_event(GameplayEvent.collect_item(_local(), &"berry", 1))
	t.assert_equal(order, [[T.COLLECT_ITEM, &"berry"], [T.COMPLETE_QUEST, quest.id], [T.COLLECT_ITEM, &"water_drop"]],
		"derived facts are queued at APPLYING, so they run before an event submitted by an observer")
	t.assert_true(GameSession._gameplay_events.peak_pending >= 2, "the queue held the derived and the re-entrant event together")
	_end()

func _test_no_op_revisions(t: Node) -> void:
	var achievements := _session([])
	_register(achievements)
	GameSession.report_gameplay_event(GameplayEvent.collect_item(_local(), &"water_drop", 1))
	var record := achievements.state_for(_local())
	for key in [AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &"water_drop"), AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &"")]:
		record.stats[key] = QuestObjectiveDefinition.MAX_AMOUNT
	var counts := [0, 0]
	achievements.achievement_state_changed.connect(func(_player: StringName, _revision: int) -> void: counts[0] += 1)
	var on_quest := func(_id: StringName, _scope: int, _owner: StringName, _revision: int) -> void: counts[1] += 1
	GameSession.quest_state_changed.connect(on_quest)
	var revision := record.revision
	GameSession.report_gameplay_event(GameplayEvent.collect_item(_local(), &"water_drop", 1))
	GameSession.quest_state_changed.disconnect(on_quest)
	t.assert_equal([counts, record.revision], [[0, 0], revision], "a saturated event publishes no achievement or quest revision")
	_end()

func _test_reward_reentry_while_publishing(t: Node) -> void:
	var stew := F.achievement(&"test_stew_reward", [F.condition(&"stew", OCCURRED, T.COLLECT_ITEM, &"mushroom_stew")])
	stew.reward_item_ids = [&"berry"]
	stew.reward_amounts = [2]
	var achievements := _session([stew])
	_register(achievements)
	var bag := GameSession.get_player_state_by_player_id(_local()).inventory
	var berries := bag.count(&"berry")
	var attempts: Array = []
	var on_bag := func() -> void: attempts.append(achievements.claim_reward(_local(), stew.id, _local()).success)
	# The handler captures `achievements`, so it is disconnected afterwards to
	# break the achievements -> connection -> lambda -> achievements cycle.
	var on_unlock := func(player: StringName, id: StringName, _cause: int) -> void:
		bag.changed.connect(on_bag)
		attempts.append(achievements.claim_reward(player, id, player).success)
		bag.changed.disconnect(on_bag)
	achievements.achievement_unlocked.connect(on_unlock)
	var observed: Array = []
	GameSession.subscribe_gameplay_events(func(event: GameplayEvent) -> void: observed.append(event.type))
	GameSession.report_gameplay_event(GameplayEvent.collect_item(_local(), &"mushroom_stew", 1))
	achievements.achievement_unlocked.disconnect(on_unlock)
	t.assert_true(attempts.size() >= 2 and attempts.back() == true and attempts.count(true) == 1, "claimed once from the unlock handler; the re-entrant bag-signal claim was refused")
	t.assert_equal(bag.count(&"berry"), berries + 2, "one payout of the defined amount")
	t.assert_equal(observed, [T.COLLECT_ITEM], "the reward grant reported no gameplay event")
	_end()

func _test_registration_and_reset(t: Node) -> void:
	var achievements := _session([])
	var apply := Callable(achievements, "apply_gameplay_event")
	t.assert_true(_register(achievements) and not _register(achievements), "a consumer registers once")
	t.assert_true(GameSession.unregister_gameplay_state_consumer(apply), "it can be removed between events")
	GameSession.report_gameplay_event(GameplayEvent.collect_item(_local(), &"berry", 1))
	t.assert_equal(_stat(T.COLLECT_ITEM, &"berry"), 0, "a removed consumer receives nothing")
	t.assert_true(_register(achievements), "and can register again")
	GameSession.report_gameplay_event(GameplayEvent.collect_item(_local(), &"berry", 1))
	t.assert_equal(_stat(T.COLLECT_ITEM, &"berry"), 1, "the re-registered consumer counts new events only")
	var old_record := achievements.state_for(_local())
	var old_revision := old_record.revision
	var stale := GameplayEvent.collect_item(_local(), &"berry", 1)
	GameSession.start_new_game()
	t.assert_equal(GameSession._gameplay_events.state_consumer_count(), 1, "a new game drops every consumer but its own shipped one")
	GameSession.report_gameplay_event(stale)
	GameSession.report_gameplay_event(GameplayEvent.collect_item(_local(), &"berry", 1))
	t.assert_equal(old_record.revision, old_revision, "the previous session's record never sees new or stale events")
	var fresh := GameSession.progression.get_personal_progression(_local()).achievements
	t.assert_true(fresh != null and fresh != old_record and fresh.stat(AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &"berry")) == 1,
		"the new session's own record counts only its new event, not the stale one")
	_end()

## STEP 5-2: the shipped session derives the completion fact and its own
## achievement consumer records it, once.
func _test_shipped_path_derives_completion(t: Node) -> void:
	GameSession.start_new_game()
	var quest := _quest(&"test_dispatch_shipped", &"collect_berry", T.COLLECT_ITEM, &"berry")
	ContentRegistry._definitions[quest.id] = quest
	_ids.append(quest.id)
	GameSession.start_quest(quest.id)
	var derived := [0]
	GameSession.subscribe_gameplay_events(func(event: GameplayEvent) -> void:
		if event.derived:
			derived[0] += 1)
	GameSession.report_gameplay_event(GameplayEvent.collect_item(_local(), &"berry", 1))
	t.assert_true(GameSession.get_shared_quest_states()[quest.id].completed, "the quest completes")
	t.assert_equal([derived[0], GameSession._gameplay_events.state_consumer_count()], [1, 1],
		"extended rules derive one COMPLETE_QUEST and the shipped session has its one achievement consumer")
	t.assert_equal([_stat(T.COMPLETE_QUEST, quest.id), _stat(T.COLLECT_ITEM, &"berry")], [1, 1],
		"the shipped consumer records the collection and the completion once each")
	_end()
