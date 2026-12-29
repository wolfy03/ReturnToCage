extends RefCounted
## STEP 3-1: extended quest definition fields, objective ids/stages and the
## event type contract shared by GameplayEvent and content validation.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType

func run(t: Node) -> void:
	_test_enum_contract(t)
	_test_shipped_compatibility(t)
	_test_targets_and_amounts(t)
	_test_objective_validation(t)
	_test_start_and_report(t)
	_test_unlocks(t)

func _test_enum_contract(t: Node) -> void:
	t.assert_equal([T.COLLECT_ITEM, T.KILL_ENEMY, T.DISCOVER_POINT, T.UPGRADE_FACILITY, T.TALK_TO_NPC],
		[0, 1, 2, 3, 4], "shipped event values 0-4 are unchanged")
	t.assert_equal([T.CRAFT_ITEM, T.COMPLETE_ADVENTURE, T.COMPLETE_QUEST, T.DEFEAT_BOSS, T.PLAYER_DEATH,
		T.SURVIVE_DURATION, T.USE_ITEM], [5, 6, 7, 8, 9, 10, 11], "new event values 5-11 are fixed")
	t.assert_equal(T.PIGEON_TRAFFIC_KILL, 12, "vehicle kill event is append-only")
	t.assert_equal(T.size(), 13, "no unreviewed event value exists")
	t.assert_equal(QuestObjectiveDefinition.QUEST_OBJECTIVE_TYPES, [0, 1, 2, 3, 4], "quest objectives allow only the original kinds")
	t.assert_true(not QuestObjectiveDefinition.is_known_type(13) and not QuestObjectiveDefinition.is_known_type(-1), "unknown event values are rejected")
	t.assert_equal([QuestDefinition.Scope.PERSONAL, QuestDefinition.Scope.PARTY, QuestDefinition.Scope.WORLD], [0, 1, 2], "scope values are unchanged")
	t.assert_equal([QuestDefinition.Category.MAIN, QuestDefinition.Category.SIDE], [0, 1], "category values")
	t.assert_equal([QuestDefinition.StartPolicy.EXPLICIT, QuestDefinition.StartPolicy.NPC, QuestDefinition.StartPolicy.AUTO], [0, 1, 2], "start policy values")
	for id in [&"collect_rusty_scrap", &"_test_quest", &"a1"]:
		t.assert_true(QuestObjectiveDefinition.is_valid_identifier(id), "identifier accepted: %s" % id)
	for id in [&"", &"1abc", &"Upper", &"has space", &"dash-ed"]:
		t.assert_true(not QuestObjectiveDefinition.is_valid_identifier(id), "identifier rejected: %s" % id)

func _test_shipped_compatibility(t: Node) -> void:
	var before := ContentRegistry.all_definitions()
	var shipped := ContentRegistry.get_definition(&"sewer_supplies") as QuestDefinition
	t.assert_true(shipped != null and shipped.validate_definition(ContentRegistry).is_empty(), "shipped sewer_supplies validates")
	t.assert_equal([shipped.scope, shipped.start_policy, shipped.report_required, shipped.repeatable],
		[QuestDefinition.Scope.PARTY, QuestDefinition.StartPolicy.EXPLICIT, false, false], "shipped quest keeps its original runtime meaning")
	t.assert_true(shipped.unlock_region_ids.is_empty() and shipped.unlock_exit_ids.is_empty() and shipped.unlock_flags.is_empty(), "shipped quest grants no new unlocks")
	t.assert_equal([shipped.objectives[0].objective_id, shipped.objectives[1].objective_id],
		[&"collect_rusty_scrap", &"upgrade_workbench"], "shipped objective ids follow the v5 index order")
	t.assert_equal([shipped.objectives[0].stage, shipped.objectives[1].stage, shipped.stage_count()], [0, 0, 1], "shipped objectives are one parallel stage")
	t.assert_equal([shipped.objectives[0].type, shipped.objectives[0].target_id, shipped.objectives[0].required_amount],
		[T.COLLECT_ITEM, &"rusty_scrap", 3], "shipped scrap objective unchanged")
	t.assert_equal([shipped.objectives[1].type, shipped.objectives[1].target_id, shipped.objectives[1].required_amount],
		[T.UPGRADE_FACILITY, &"workbench", 1], "shipped workbench objective unchanged")
	t.assert_equal([shipped.reward_item_ids, shipped.reward_amounts], [[&"mushroom_stew"], [1]], "shipped reward unchanged")
	var extended := F.sewer_supplies_extended()
	t.assert_true(extended.validate_definition(ContentRegistry).is_empty(), "Milo offer/report variant of sewer_supplies validates")
	for enemy_id in [&"sewer_beetle", &"frog"]:
		t.assert_true(not (ContentRegistry.get_definition(enemy_id) as EnemyDefinition).is_boss, "shipped enemy %s is not a boss" % enemy_id)
	t.assert_equal(ContentRegistry.all_definitions(), before, "no test content was registered")

func _test_targets_and_amounts(t: Node) -> void:
	var cases := [
		[T.COLLECT_ITEM, &"rusty_scrap", true], [T.COLLECT_ITEM, &"workbench", false],
		[T.KILL_ENEMY, &"sewer_beetle", true], [T.KILL_ENEMY, &"berry", false],
		[T.DISCOVER_POINT, &"sewer_ladder", true], [T.DISCOVER_POINT, &"sewer_region", false],
		[T.UPGRADE_FACILITY, &"workbench", true], [T.UPGRADE_FACILITY, &"rusty_scrap", false],
		[T.TALK_TO_NPC, &"milo", true], [T.TALK_TO_NPC, &"Milo", false],
		[T.CRAFT_ITEM, &"mushroom_stew", true], [T.CRAFT_ITEM, &"rusty_scrap", false],
		[T.COMPLETE_ADVENTURE, &"sewer_region", true], [T.COMPLETE_ADVENTURE, &"sewer_gate", false],
		[T.COMPLETE_QUEST, &"sewer_supplies", true], [T.COMPLETE_QUEST, &"workbench", false],
		[T.DEFEAT_BOSS, &"sewer_beetle", false],
		[T.PLAYER_DEATH, &"player_death", true], [T.PLAYER_DEATH, &"milo", false],
		[T.SURVIVE_DURATION, &"survive_seconds", true], [T.SURVIVE_DURATION, &"player_death", false],
		[T.USE_ITEM, &"mushroom_stew", true], [T.USE_ITEM, &"return_seed", true],
		[T.USE_ITEM, &"rusty_scrap", false], [T.USE_ITEM, &"twig_sword", false],
	]
	for row in cases:
		t.assert_equal(QuestObjectiveDefinition.valid_target(row[0], row[1], ContentRegistry), row[2],
			"%s target %s valid=%s" % [T.keys()[row[0]], row[1], row[2]])
	for kind in T.values():
		t.assert_true(not QuestObjectiveDefinition.valid_target(kind, &"", ContentRegistry), "%s rejects an empty target" % T.keys()[kind])
	var boss := (ContentRegistry.get_definition(&"sewer_beetle") as EnemyDefinition).duplicate() as EnemyDefinition
	boss.id = &"test_sewer_king"
	boss.is_boss = true
	var overlay := ContentOverlayRegistry.new(ContentRegistry, [boss])
	t.assert_true(QuestObjectiveDefinition.valid_target(T.DEFEAT_BOSS, boss.id, overlay), "explicitly classified boss is a DEFEAT_BOSS target")
	t.assert_true(QuestObjectiveDefinition.valid_target(T.KILL_ENEMY, boss.id, overlay), "a boss is still a KILL_ENEMY target")
	t.assert_true(not ContentRegistry.has_id(boss.id), "overlay did not register the boss")
	overlay.free()

	var actor := &"player_test"
	var max_amount := QuestObjectiveDefinition.MAX_AMOUNT
	var events := [
		[T.COLLECT_ITEM, actor, &"rusty_scrap", 1, true], [T.COLLECT_ITEM, actor, &"rusty_scrap", max_amount, true],
		[T.COLLECT_ITEM, actor, &"rusty_scrap", 0, false], [T.COLLECT_ITEM, &"", &"rusty_scrap", 1, false],
		[T.KILL_ENEMY, actor, &"sewer_beetle", 5, true], [T.KILL_ENEMY, &"", &"sewer_beetle", 1, false],
		[T.UPGRADE_FACILITY, &"", &"workbench", 1, true], [T.DISCOVER_POINT, &"", &"sewer_ladder", 1, true],
		[T.CRAFT_ITEM, actor, &"mushroom_stew", 4, true], [T.CRAFT_ITEM, &"", &"mushroom_stew", 1, false],
		[T.COMPLETE_ADVENTURE, actor, &"sewer_region", 1, true], [T.COMPLETE_ADVENTURE, actor, &"sewer_region", 2, false],
		[T.COMPLETE_QUEST, &"", &"sewer_supplies", 1, true], [T.COMPLETE_QUEST, actor, &"sewer_supplies", 2, false],
		[T.PLAYER_DEATH, actor, &"player_death", 1, true], [T.PLAYER_DEATH, actor, &"player_death", 2, false],
		[T.PLAYER_DEATH, &"", &"player_death", 1, false],
		[T.SURVIVE_DURATION, actor, &"survive_seconds", 600, true], [T.SURVIVE_DURATION, &"", &"survive_seconds", 1, false],
		[T.PIGEON_TRAFFIC_KILL, actor, &"pigeon_diver", 1, true],
		[T.PIGEON_TRAFFIC_KILL, actor, &"pigeon_bruiser", 1, true],
		[T.PIGEON_TRAFFIC_KILL, actor, &"frog", 1, false],
		[T.PIGEON_TRAFFIC_KILL, &"", &"pigeon_diver", 1, false],
		[T.PIGEON_TRAFFIC_KILL, actor, &"pigeon_diver", 2, false],
		[T.USE_ITEM, actor, &"water_drop", 1, true], [T.USE_ITEM, &"", &"water_drop", 1, false],
	]
	for row in events:
		var event := GameplayEvent.new(row[0], row[1], row[2], row[3])
		t.assert_equal(event.is_valid(ContentRegistry), row[4], "event %s actor=%s amount=%d valid=%s" % [T.keys()[row[0]], row[1], row[3], row[4]])
	var overflow := GameplayEvent.new(T.COLLECT_ITEM, actor, &"rusty_scrap", 1)
	overflow.amount = max_amount + 1
	t.assert_true(not overflow.is_valid(ContentRegistry), "amount above signed int32 is rejected")
	var unknown := GameplayEvent.new(T.COLLECT_ITEM, actor, &"rusty_scrap", 1)
	unknown.type = 13 as QuestObjectiveDefinition.ObjectiveType
	t.assert_true(not unknown.is_valid(ContentRegistry), "unknown event type is rejected")

func _test_objective_validation(t: Node) -> void:
	t.assert_true(F.sewer_cleanup().validate_definition(ContentRegistry).is_empty(), "staged sewer_cleanup fixture validates")
	var same_target := F.quest(&"test_same_target", [
		F.objective(&"scrap_first", T.COLLECT_ITEM, &"rusty_scrap", 2),
		F.objective(&"scrap_second", T.COLLECT_ITEM, &"rusty_scrap", 3),
		F.objective(&"scrap_later", T.COLLECT_ITEM, &"rusty_scrap", 1, 1),
	])
	t.assert_true(same_target.validate_definition(ContentRegistry).is_empty(), "same type/target objectives with distinct ids validate in one or several stages")
	var cases := {
		"empty objective_id": [F.objective(&"", T.COLLECT_ITEM, &"berry")],
		"must be lowercase snake_case": [F.objective(&"Bad Id", T.COLLECT_ITEM, &"berry")],
		"duplicate objective_id": [F.objective(&"same", T.COLLECT_ITEM, &"berry"), F.objective(&"same", T.KILL_ENEMY, &"frog")],
		"invalid quest objective stage": [F.objective(&"negative", T.COLLECT_ITEM, &"berry", 1, -1)],
		"contiguous from 0 (missing stage 1)": [F.objective(&"zero", T.COLLECT_ITEM, &"berry", 1, 0), F.objective(&"two", T.COLLECT_ITEM, &"berry", 1, 2)],
		"contiguous from 0 (missing stage 0)": [F.objective(&"one", T.COLLECT_ITEM, &"berry", 1, 1)],
		"invalid quest objective amount": [F.objective(&"zero_amount", T.COLLECT_ITEM, &"berry", 0)],
		"target type mismatch": [F.objective(&"wrong_target", T.KILL_ENEMY, &"berry")],
		"cannot be a quest objective": [F.objective(&"quest_chain", T.COMPLETE_QUEST, &"sewer_supplies")],
		"invalid quest objective type": [F.objective(&"unknown", 13, &"berry")],
	}
	for fragment: String in cases:
		var objectives: Array[QuestObjectiveDefinition] = []
		objectives.assign(cases[fragment])
		var errors := F.quest(&"test_objectives", objectives).validate_definition(ContentRegistry)
		t.assert_true(_has(errors, fragment), "objective validation reports: %s" % fragment)
	var too_large := F.objective(&"huge", T.COLLECT_ITEM, &"berry")
	too_large.required_amount = 10000
	t.assert_true(_has(F.quest(&"test_huge", [too_large]).validate_definition(ContentRegistry), "invalid quest objective amount"), "objective amount above 9999 rejected")
	t.assert_true(_has(F.quest(&"test_empty", []).validate_definition(ContentRegistry), "quest has no objectives"), "quest without objectives rejected")
	var bad_id := F.simple_quest(&"BadQuest")
	t.assert_true(_has(bad_id.validate_definition(ContentRegistry), "quest id must be lowercase snake_case"), "quest id format enforced")

func _test_start_and_report(t: Node) -> void:
	var fragments := [
		"NPC start policy needs offer_npc_id", "unknown offer NPC", "offer_npc_id is only used by the NPC start policy",
		"AUTO start policy cannot be repeatable", "report_required needs report_npc_id", "unknown report NPC",
		"report_npc_id is set but report_required is false", "invalid quest start policy", "invalid quest category",
	]
	for fragment: String in fragments:
		var quest := F.simple_quest(&"test_start_report")
		_break_start_or_report(quest, fragment)
		t.assert_true(_has(quest.validate_definition(ContentRegistry), fragment), "start/report validation reports: %s" % fragment)
	var auto := F.simple_quest(&"test_auto")
	auto.start_policy = QuestDefinition.StartPolicy.AUTO
	t.assert_true(auto.validate_definition(ContentRegistry).is_empty(), "non-repeatable AUTO quest validates")
	var repeat_main := F.simple_quest(&"test_repeat_main")
	repeat_main.category = QuestDefinition.Category.MAIN
	repeat_main.repeatable = true
	t.assert_true(repeat_main.validate_definition(ContentRegistry).is_empty(), "MAIN and repeatable combine independently")

func _test_unlocks(t: Node) -> void:
	var shared := F.simple_quest(&"test_unlocks")
	shared.unlock_region_ids = [&"forest_region"]
	shared.unlock_exit_ids = [&"forest_gate"]
	shared.unlock_flags = [&"field_route_unlocked"]
	t.assert_true(shared.validate_definition(ContentRegistry).is_empty(), "PARTY quest may unlock shared region, exit and flag")
	var personal := shared.duplicate() as QuestDefinition
	personal.id = &"test_personal_unlocks"
	personal.scope = QuestDefinition.Scope.PERSONAL
	t.assert_true(_has(personal.validate_definition(ContentRegistry), "PERSONAL quest cannot unlock shared"), "PERSONAL quest cannot open the shared world")
	var wrong := F.simple_quest(&"test_wrong_unlocks")
	wrong.unlock_region_ids = [&"sewer_gate"]
	wrong.unlock_exit_ids = [&"sewer_region"]
	wrong.unlock_flags = [&"Bad Flag", &"Bad Flag"]
	var errors := wrong.validate_definition(ContentRegistry)
	for fragment in ["unknown unlock region sewer_gate", "unknown unlock exit sewer_region", "unlock flag Bad Flag must be", "duplicate unlock Bad Flag"]:
		t.assert_true(_has(errors, fragment), "unlock validation reports: %s" % fragment)
	var reward := F.simple_quest(&"test_reward_range")
	reward.reward_item_ids = [&"berry", &"rusty_scrap"]
	reward.reward_amounts = [0, 10000]
	errors = reward.validate_definition(ContentRegistry)
	t.assert_true(not _has(errors, "negative quest reward") and _has(errors, "quest reward amount above 9999"), "legacy zero reward stays allowed, oversized reward rejected")

func _break_start_or_report(quest: QuestDefinition, fragment: String) -> void:
	match fragment:
		"NPC start policy needs offer_npc_id":
			quest.start_policy = QuestDefinition.StartPolicy.NPC
		"unknown offer NPC":
			quest.start_policy = QuestDefinition.StartPolicy.NPC
			quest.offer_npc_id = &"nobody"
		"offer_npc_id is only used by the NPC start policy":
			quest.offer_npc_id = &"milo"
		"AUTO start policy cannot be repeatable":
			quest.start_policy = QuestDefinition.StartPolicy.AUTO
			quest.repeatable = true
		"report_required needs report_npc_id":
			quest.report_required = true
		"unknown report NPC":
			quest.report_required = true
			quest.report_npc_id = &"nobody"
		"report_npc_id is set but report_required is false":
			quest.report_npc_id = &"milo"
		"invalid quest start policy":
			quest.start_policy = 7 as QuestDefinition.StartPolicy
		"invalid quest category":
			quest.category = 5 as QuestDefinition.Category

func _has(errors: PackedStringArray, fragment: String) -> bool:
	for error in errors:
		if error.contains(fragment):
			return true
	return false
