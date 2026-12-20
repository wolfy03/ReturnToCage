extends RefCounted
## STEP 3-1: AchievementDefinition / AchievementConditionDefinition contract.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const STAT := AchievementConditionDefinition.Kind.STAT_THRESHOLD
const OCCURRED := AchievementConditionDefinition.Kind.EVENT_OCCURRED

func run(t: Node) -> void:
	var C := AchievementDefinition.Category
	t.assert_equal([C.EXPLORATION, C.COMBAT, C.COLLECTION, C.SURVIVAL, C.SETTLEMENT, C.QUEST, C.SPECIAL],
		[0, 1, 2, 3, 4, 5, 6], "achievement category values are fixed")
	t.assert_equal([STAT, OCCURRED], [0, 1], "condition kind values are fixed")
	_test_fixtures(t)
	_test_condition_rules(t)
	_test_definition_rules(t)
	_test_keys(t)

func _test_fixtures(t: Node) -> void:
	var before := ContentRegistry.all_definitions()
	var fixtures := F.verification_achievements()
	t.assert_equal(fixtures.size(), 10, "ten F-4 verification achievements")
	var candidates: Array[ContentDefinition] = []
	candidates.assign(fixtures)
	var overlay := ContentOverlayRegistry.new(ContentRegistry, candidates)
	var errors := ContentRegistry.validate_batch(candidates)
	t.assert_equal(errors, PackedStringArray(), "F-4 fixtures validate as one batch")
	var hidden := 0
	var rewarded := 0
	for achievement in fixtures:
		hidden += 1 if achievement.hidden else 0
		rewarded += 1 if achievement.has_reward() else 0
		t.assert_true(overlay.get_definition(achievement.id) == achievement, "overlay serves %s" % achievement.id)
	t.assert_equal([hidden, rewarded], [1, 1], "fixtures include one hidden and one rewarded achievement")
	t.assert_equal((overlay.get_definition(&"sewer_veteran") as AchievementDefinition).conditions.size(), 3, "composite achievement has three AND conditions")
	t.assert_equal(ContentRegistry.all_definitions(), before, "fixtures stay out of the production registry")
	overlay.free()

func _test_condition_rules(t: Node) -> void:
	var cases := [
		["empty condition_id", F.condition(&"", STAT, T.COLLECT_ITEM, &"berry")],
		["condition_id must be lowercase", F.condition(&"Bad", STAT, T.COLLECT_ITEM, &"berry")],
		["all_targets condition must leave target_id empty", F.condition(&"c", STAT, T.COLLECT_ITEM, &"berry", 1, true)],
		["condition needs target_id or all_targets", F.condition(&"c", STAT, T.COLLECT_ITEM, &"")],
		["has a single fixed target", F.condition(&"c", STAT, T.PLAYER_DEATH, &"", 1, true)],
		["is not valid for KILL_ENEMY", F.condition(&"c", STAT, T.KILL_ENEMY, &"berry")],
		["is not valid for DEFEAT_BOSS", F.condition(&"c", OCCURRED, T.DEFEAT_BOSS, &"sewer_beetle")],
		["EVENT_OCCURRED condition threshold must be 1", F.condition(&"c", OCCURRED, T.COLLECT_ITEM, &"berry", 2)],
		["condition threshold out of range", F.condition(&"c", STAT, T.COLLECT_ITEM, &"berry", 0)],
		["invalid achievement event type", F.condition(&"c", STAT, 12, &"berry")],
		["invalid achievement condition kind", F.condition(&"c", 5, T.COLLECT_ITEM, &"berry")],
	]
	for row in cases:
		var errors := (row[1] as AchievementConditionDefinition).validate_condition(&"test_owner", ContentRegistry)
		t.assert_true(_has(errors, row[0]), "condition validation reports: %s" % row[0])
	var valid := [
		F.condition(&"deaths", STAT, T.PLAYER_DEATH, &"player_death", 3),
		F.condition(&"survive", STAT, T.SURVIVE_DURATION, &"survive_seconds", 3600),
		F.condition(&"any_boss", OCCURRED, T.DEFEAT_BOSS, &"", 1, true),
		F.condition(&"quest", OCCURRED, T.COMPLETE_QUEST, &"sewer_supplies"),
		F.condition(&"any_quest", STAT, T.COMPLETE_QUEST, &"", 5, true),
		F.condition(&"craft", STAT, T.CRAFT_ITEM, &"leaf_vest", 2),
		F.condition(&"use", STAT, T.USE_ITEM, &"return_seed", 1),
		F.condition(&"trip", OCCURRED, T.COMPLETE_ADVENTURE, &"forest_region"),
		F.condition(&"max", STAT, T.COLLECT_ITEM, &"berry", QuestObjectiveDefinition.MAX_AMOUNT),
	]
	for condition: AchievementConditionDefinition in valid:
		t.assert_equal(condition.validate_condition(&"test_owner", ContentRegistry), PackedStringArray(),
			"valid condition %s" % condition.condition_id)

func _test_definition_rules(t: Node) -> void:
	var base := func() -> AchievementDefinition:
		return F.achievement(&"test_rules", [F.condition(&"berries", STAT, T.COLLECT_ITEM, &"berry", 5)])
	var empty: AchievementDefinition = base.call()
	empty.conditions = []
	t.assert_true(_has(empty.validate_definition(ContentRegistry), "achievement has no conditions"), "empty condition list rejected")
	var untitled: AchievementDefinition = base.call()
	untitled.title = "  "
	t.assert_true(_has(untitled.validate_definition(ContentRegistry), "achievement needs a title"), "title required")
	var duplicate: AchievementDefinition = base.call()
	duplicate.conditions = [F.condition(&"same", STAT, T.COLLECT_ITEM, &"berry"), F.condition(&"same", STAT, T.KILL_ENEMY, &"frog")]
	t.assert_true(_has(duplicate.validate_definition(ContentRegistry), "duplicate condition_id same"), "duplicate condition_id rejected")
	var bad_id: AchievementDefinition = base.call()
	bad_id.id = &"Bad-Id"
	t.assert_true(_has(bad_id.validate_definition(ContentRegistry), "achievement id must be lowercase"), "achievement id format enforced")
	var category: AchievementDefinition = base.call()
	category.category = 9 as AchievementDefinition.Category
	t.assert_true(_has(category.validate_definition(ContentRegistry), "invalid achievement category"), "category range enforced")
	var reward_cases := [
		[[&"berry"], [], "achievement reward arrays differ"],
		[[&"workbench"], [1], "missing reward item workbench"],
		[[&"berry"], [0], "achievement reward amount must be 1..9999"],
		[[&"berry"], [10000], "achievement reward amount must be 1..9999"],
	]
	for row in reward_cases:
		var rewarded: AchievementDefinition = base.call()
		rewarded.reward_item_ids.assign(row[0])
		rewarded.reward_amounts.assign(row[1])
		t.assert_true(_has(rewarded.validate_definition(ContentRegistry), row[2]), "reward validation reports: %s" % row[2])
	var no_reward: AchievementDefinition = base.call()
	t.assert_true(no_reward.validate_definition(ContentRegistry).is_empty() and not no_reward.has_reward(), "empty reward arrays mean no reward")

func _test_keys(t: Node) -> void:
	var specific := F.condition(&"a", STAT, T.KILL_ENEMY, &"frog")
	var every := F.condition(&"b", STAT, T.KILL_ENEMY, &"", 1, true)
	t.assert_equal(specific.stat_key(), &"1:frog", "specific stat key is type:target")
	t.assert_equal(every.stat_key(), &"1:*", "all-targets key is an explicit bucket")
	t.assert_true(AchievementConditionDefinition.make_key(T.KILL_ENEMY, &"frog") != AchievementConditionDefinition.make_key(T.COLLECT_ITEM, &"frog"),
		"keys of different event types never collide")

func _has(errors: PackedStringArray, fragment: String) -> bool:
	for error in errors:
		if error.contains(fragment):
			return true
	return false
