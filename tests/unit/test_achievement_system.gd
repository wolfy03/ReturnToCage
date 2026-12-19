extends RefCounted
## STEP 3-3: AchievementSystem aggregation, evaluation, re-evaluation and the
## hidden display contract, in an isolated domain.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const H := preload("res://tests/fixtures/quest_domain_harness.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const STAT := AchievementConditionDefinition.Kind.STAT_THRESHOLD
const OCCURRED := AchievementConditionDefinition.Kind.EVENT_OCCURRED

func run(t: Node) -> void:
	var shipped := F.set_aside_achievements()
	_test_stats_without_quests(t)
	_test_composite_and_multiple(t)
	_test_per_player(t)
	_test_index(t)
	_test_reevaluation(t)
	_test_hidden_presentation(t)
	_test_shipped_path_records(t)
	F.put_back(shipped)

func _content(extra: Array[ContentDefinition] = []) -> Array[ContentDefinition]:
	var result: Array[ContentDefinition] = []
	result.assign(F.verification_achievements())
	result.append_array(extra)
	return result

## Scenario 5 (achievement side): statistics count before any quest exists.
func _test_stats_without_quests(t: Node) -> void:
	var ten := F.achievement(&"ten_beetles", [F.condition(&"beetles", STAT, T.KILL_ENEMY, &"sewer_beetle", 10)], AchievementDefinition.Category.COMBAT)
	var h := H.new(_content([ten]))
	var a := &"player_a"
	var unlocked: Array = []
	h.achievements.achievement_unlocked.connect(func(player: StringName, id: StringName, cause: int) -> void: unlocked.append([player, id, cause]))
	for i in 7:
		h.achieve(T.KILL_ENEMY, a, &"sewer_beetle")
	var state := h.achievements.state_for(a)
	t.assert_equal(state.stat(AchievementConditionDefinition.make_key(T.KILL_ENEMY, &"sewer_beetle")), 7, "kills count with no quest accepted")
	t.assert_true(state.is_unlocked(&"first_kill") and not state.is_unlocked(&"ten_beetles"), "first kill unlocked, ten not yet")
	h.now += 60
	for i in 3:
		h.achieve(T.KILL_ENEMY, a, &"sewer_beetle")
	t.assert_true(state.is_unlocked(&"ten_beetles"), "the tenth kill unlocks the ten-kill achievement")
	t.assert_equal(state.unlock_record(&"ten_beetles").unlocked_at_utc, h.now, "unlock time comes from the injected clock")
	var first_time := state.unlock_record(&"first_kill").unlocked_at_utc
	h.now += 60
	h.achieve(T.KILL_ENEMY, a, &"sewer_beetle")
	t.assert_equal(state.unlock_record(&"first_kill").unlocked_at_utc, first_time, "later events never move the first unlock time")
	t.assert_equal(unlocked.filter(func(row: Array) -> bool: return row[1] == &"first_kill").size(), 1, "an achievement is announced once")
	t.assert_true(unlocked.all(func(row: Array) -> bool: return row[2] == AchievementState.Cause.LIVE_EVENT), "live unlocks are marked LIVE_EVENT")
	var before := state.revision
	t.assert_true(not h.achieve(T.KILL_ENEMY, &"", &"sewer_beetle").has_changes(), "an environment kill builds no personal statistic")
	t.assert_true(not h.achieve(T.KILL_ENEMY, &"player_unknown", &"sewer_beetle").has_changes(), "a player without personal progression is ignored")
	t.assert_equal(state.revision, before, "ignored events change nothing")
	h.dispose()

## Scenario 6 and simultaneous unlocks.
func _test_composite_and_multiple(t: Node) -> void:
	var h := H.new(_content())
	var a := &"player_a"
	var state := h.achievements.state_for(a)
	h.achieve(T.COLLECT_ITEM, a, &"rusty_scrap", 10)
	h.achieve(T.KILL_ENEMY, a, &"sewer_beetle", 5)
	t.assert_true(not state.is_unlocked(&"sewer_veteran"), "two of three AND conditions are not enough")
	var changes := h.achieve(T.DISCOVER_POINT, a, &"sewer_ladder")
	t.assert_true(state.is_unlocked(&"sewer_veteran"), "all three conditions unlock the composite achievement")
	t.assert_true(changes.unlocked.has(&"sewer_veteran") and changes.unlocked.has(&"first_discovery"), "one event can unlock several achievements")
	t.assert_true(state.is_unlocked(&"first_collect") and state.is_unlocked(&"first_upgrade") == false, "unrelated achievements stay as they are")
	var revision := state.revision
	var repeat := h.achieve(T.DISCOVER_POINT, a, &"sewer_ladder")
	t.assert_true(repeat.unlocked.is_empty(), "a repeated fact unlocks nothing new")
	t.assert_true(state.revision == revision + 1 and repeat.has_changes(), "the repeat still counts toward the discovery total")
	h.dispose()

## Scenario 7: statistics belong to the contributor only.
func _test_per_player(t: Node) -> void:
	var party := F.quest(&"test_party_hunt", [F.objective(&"kill_beetles", T.KILL_ENEMY, &"sewer_beetle", 3)])
	var h := H.new(_content([party]))
	h.system.start_quest(party.id, &"player_a")
	var event := GameplayEvent.new(T.KILL_ENEMY, &"player_b", &"sewer_beetle", 1)
	var quest_changes := h.system.apply_gameplay_event(event)
	var achievement_changes := h.achievements.apply_gameplay_event(event)
	h.achievements.apply_gameplay_event(GameplayEvent.new(T.COLLECT_ITEM, &"player_b", &"berry", 2))
	var key := AchievementConditionDefinition.make_key(T.KILL_ENEMY, &"sewer_beetle")
	t.assert_equal([h.achievements.state_for(&"player_b").stat(key), h.achievements.state_for(&"player_a").stat(key),
		h.achievements.state_for(&"player_c").stat(key)], [1, 0, 0], "only B's statistics move")
	t.assert_equal(h.state(party.id).objective_progress(&"kill_beetles"), 1, "the shared quest moves once by the usual rule")
	t.assert_equal([quest_changes.size(), achievement_changes.player_id], [1, &"player_b"], "one quest change and one personal record, no fan-out")
	t.assert_true(h.achievements.state_for(&"player_b").is_unlocked(&"first_kill") and not h.achievements.state_for(&"player_a").is_unlocked(&"first_kill"),
		"the same achievement is independent per player")
	h.dispose()

func _test_index(t: Node) -> void:
	var twice := F.achievement(&"frog_double", [
		F.condition(&"frogs", STAT, T.KILL_ENEMY, &"frog", 2),
		F.condition(&"frog_seen", OCCURRED, T.KILL_ENEMY, &"frog"),
	])
	var h := H.new(_content([twice]))
	var frog_list := h.achievements.indexed_definitions(AchievementConditionDefinition.make_key(T.KILL_ENEMY, &"frog"))
	t.assert_equal(frog_list.filter(func(d: AchievementDefinition) -> bool: return d.id == &"frog_double").size(), 1,
		"two conditions on one key list the achievement once")
	var any_kill := h.achievements.indexed_definitions(AchievementConditionDefinition.make_key(T.KILL_ENEMY, &""))
	t.assert_equal(any_kill.map(func(d: AchievementDefinition) -> StringName: return d.id), [&"first_kill", &"hundred_kills"],
		"the all-targets bucket lists only all-target conditions")
	var changes := h.achieve(T.COLLECT_ITEM, &"player_a", &"water_drop")
	t.assert_equal(changes.candidates_checked, 1, "an event checks only achievements on its keys (first_collect)")
	h.dispose()

## Scenario 10: a definition added after the statistics exist.
func _test_reevaluation(t: Node) -> void:
	var h := H.new(_content())
	var a := &"player_a"
	for i in 12:
		h.achieve(T.KILL_ENEMY, a, &"frog")
	var state := h.achievements.state_for(a)
	var bag := h.players[a].inventory.count(&"berry")
	var late := F.achievement(&"late_frog_hunter", [F.condition(&"frogs", STAT, T.KILL_ENEMY, &"frog", 10)])
	late.reward_item_ids = [&"berry"]
	late.reward_amounts = [1]
	h.registry.add(late)
	t.assert_true(not state.is_unlocked(late.id), "adding a definition alone unlocks nothing")
	h.achievements.rebuild_index()
	var unlocked: Array = []
	h.achievements.achievement_unlocked.connect(func(_p: StringName, id: StringName, cause: int) -> void: unlocked.append([id, cause]))
	var changes := h.achievements.reevaluate_owner(a)
	h.achievements.publish_changes(changes)
	t.assert_true(state.is_unlocked(late.id), "stored statistics satisfy the new definition")
	t.assert_equal(unlocked, [[late.id, AchievementState.Cause.REEVALUATION]], "re-evaluation unlocks are told apart from live ones")
	t.assert_true(not changes.unlocked.has(&"first_kill") and not changes.unlocked.has(&"secret_frog_hunter"), "existing unlocks are not repeated")
	t.assert_equal(state.unlock_record(late.id).reward_status, AchievementState.RewardStatus.PENDING, "its reward waits for a manual claim")
	t.assert_equal(h.players[a].inventory.count(&"berry"), bag, "re-evaluation pays nothing")
	t.assert_true(not h.achievements.reevaluate_owner(a).has_changes(), "a second re-evaluation changes nothing")
	h.dispose()

func _test_hidden_presentation(t: Node) -> void:
	var h := H.new(_content())
	var a := &"player_a"
	var hidden := h.achievements.presentation_for(a, &"secret_frog_hunter")
	t.assert_equal([hidden["concealed"], hidden["title"], hidden["description"], hidden["conditions"]], [true, "", "", []],
		"a locked hidden achievement shows no title, description or conditions")
	for i in 3:
		h.achieve(T.KILL_ENEMY, a, &"frog")
	var shown := h.achievements.presentation_for(a, &"secret_frog_hunter")
	t.assert_true(not shown["concealed"] and shown["title"] != "" and shown["unlocked"], "the hidden achievement is evaluated and shown once unlocked")
	var visible := h.achievements.presentation_for(&"player_b", &"scrap_hoarder")
	t.assert_equal([visible["concealed"], visible["conditions"][0]["threshold"], visible["conditions"][0]["progress"]], [false, 100, 0],
		"a normal achievement shows its conditions and progress")
	h.dispose()

## STEP 5-2: the shipped session records achievements through its own consumer.
func _test_shipped_path_records(t: Node) -> void:
	GameSession.start_new_game()
	var local := GameSession.get_local_player_id()
	t.assert_true(GameSession.progression.get_personal_progression(local).achievements == null, "a new game starts with no record")
	GameSession.report_gameplay_event(GameplayEvent.collect_item(local, &"berry", 1))
	var record := GameSession.progression.get_personal_progression(local).achievements
	t.assert_true(record != null and record.player_id == local and record.stat(AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &"berry")) == 1,
		"the shipped consumer records the collection under the contributor")
	t.assert_true(GameSession.get_achievement_system() != null and GameSession.get_achievement_system().state_for(local) == record,
		"the shipped achievement system owns that record")
	t.assert_true(SaveManager.can_save().success, "Save v6 accepts the record")
	var exported: Dictionary = GameSession.export_persistent_state().get("players", {}).get(String(local), {})
	t.assert_equal(exported.get("personal_progression", {}).get("achievements", {}).get("stats", []).size(), 2,
		"the persistent export writes the target statistic and its bucket")
	t.assert_true(GameSession.export_state().is_empty(), "the v5-shaped flat export still refuses it")
	GameSession.start_new_game()
	t.assert_true(GameSession.progression.get_personal_progression(local).achievements == null and SaveManager.can_save().success,
		"a new game drops the record")
