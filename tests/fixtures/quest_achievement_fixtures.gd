class_name QuestAchievementFixtures
extends RefCounted
## Builders for quest/achievement test content. Nothing here is registered in
## ContentRegistry: tests lay the result over it with ContentOverlayRegistry.
## Targets use real shipped IDs so GameplayEvent.is_valid(ContentRegistry) holds.

const T := QuestObjectiveDefinition.ObjectiveType
const STAT := AchievementConditionDefinition.Kind.STAT_THRESHOLD
const OCCURRED := AchievementConditionDefinition.Kind.EVENT_OCCURRED

## Scenarios set after the prologue use the original, established settlement.
## Keep the shipped start resource untouched and restore it on session setup.
static func established_start() -> void:
	var original := GameSession.get_start_definition()
	var start := original.duplicate(true) as GameStartDefinition
	start.unlocked_flags.erase(&"crash_landing")
	ContentRegistry._definitions[start.id] = start
	GameSession.session_reset.connect(func() -> void: ContentRegistry._definitions[start.id] = original, CONNECT_ONE_SHOT)

## Cases that state exactly which achievements one event unlocks run without the
## shipped ones: call this first and put_back() with its result last. Shipped
## content has its own tests (test_production_*).
static func set_aside_achievements() -> Array[ContentDefinition]:
	var shipped: Array[ContentDefinition] = []
	for definition in ContentRegistry.all_definitions():
		if definition is AchievementDefinition:
			shipped.append(definition)
			ContentRegistry._definitions.erase(definition.id)
	return shipped

static func put_back(definitions: Array[ContentDefinition]) -> void:
	for definition in definitions:
		ContentRegistry._definitions[definition.id] = definition

static func objective(objective_id: StringName, type: int, target: StringName, amount: int = 1, stage: int = 0) -> QuestObjectiveDefinition:
	var result := QuestObjectiveDefinition.new()
	result.objective_id = objective_id
	result.type = type as QuestObjectiveDefinition.ObjectiveType
	result.target_id = target
	result.required_amount = amount
	result.stage = stage
	return result

static func quest(id: StringName, objectives: Array[QuestObjectiveDefinition],
		scope: QuestDefinition.Scope = QuestDefinition.Scope.PARTY) -> QuestDefinition:
	var result := QuestDefinition.new()
	result.id = id
	result.title = String(id)
	result.scope = scope
	result.objectives = objectives
	return result

## Simple valid quest with one stage-0 collect objective.
static func simple_quest(id: StringName, scope: QuestDefinition.Scope = QuestDefinition.Scope.PARTY) -> QuestDefinition:
	return quest(id, [objective(&"collect_berry", T.COLLECT_ITEM, &"berry")], scope)

## The shipped sewer_supplies expressed with the extended fields (B-6): Milo
## offers and receives the report, same objectives, reward and PARTY scope.
static func sewer_supplies_extended() -> QuestDefinition:
	var result := quest(&"sewer_supplies_extended", [
		objective(&"collect_rusty_scrap", T.COLLECT_ITEM, &"rusty_scrap", 3),
		objective(&"upgrade_workbench", T.UPGRADE_FACILITY, &"workbench", 1),
	])
	result.category = QuestDefinition.Category.MAIN
	result.start_policy = QuestDefinition.StartPolicy.NPC
	result.offer_npc_id = &"milo"
	result.report_required = true
	result.report_npc_id = &"milo"
	result.reward_item_ids = [&"mushroom_stew"]
	result.reward_amounts = [1]
	return result

## C-3 staged example with real targets: gather, then fight, then discover.
static func sewer_cleanup() -> QuestDefinition:
	return quest(&"sewer_cleanup", [
		objective(&"collect_rusty_scrap", T.COLLECT_ITEM, &"rusty_scrap", 3, 0),
		objective(&"upgrade_workbench", T.UPGRADE_FACILITY, &"workbench", 1, 0),
		objective(&"kill_sewer_beetle", T.KILL_ENEMY, &"sewer_beetle", 5, 1),
		objective(&"discover_sewer_ladder", T.DISCOVER_POINT, &"sewer_ladder", 1, 2),
	])

static func condition(condition_id: StringName, kind: int, type: int, target: StringName = &"",
		threshold: int = 1, all_targets: bool = false) -> AchievementConditionDefinition:
	var result := AchievementConditionDefinition.new()
	result.condition_id = condition_id
	result.kind = kind as AchievementConditionDefinition.Kind
	result.event_type = type as QuestObjectiveDefinition.ObjectiveType
	result.target_id = target
	result.threshold = threshold
	result.all_targets = all_targets
	return result

static func achievement(id: StringName, conditions: Array[AchievementConditionDefinition],
		category: AchievementDefinition.Category = AchievementDefinition.Category.SPECIAL) -> AchievementDefinition:
	var result := AchievementDefinition.new()
	result.id = id
	result.title = String(id).capitalize()
	result.category = category
	result.conditions = conditions
	return result

## F-4: the ten verification achievements.
static func verification_achievements() -> Array[AchievementDefinition]:
	var C := AchievementDefinition.Category
	var first_collect := achievement(&"first_collect", [condition(&"any_item", OCCURRED, T.COLLECT_ITEM, &"", 1, true)], C.COLLECTION)
	var scrap_hoarder := achievement(&"scrap_hoarder", [condition(&"scrap", STAT, T.COLLECT_ITEM, &"rusty_scrap", 100)], C.COLLECTION)
	var first_kill := achievement(&"first_kill", [condition(&"any_enemy", OCCURRED, T.KILL_ENEMY, &"", 1, true)], C.COMBAT)
	var hundred_kills := achievement(&"hundred_kills", [condition(&"kills", STAT, T.KILL_ENEMY, &"", 100, true)], C.COMBAT)
	var first_discovery := achievement(&"first_discovery", [condition(&"any_point", OCCURRED, T.DISCOVER_POINT, &"", 1, true)], C.EXPLORATION)
	var first_upgrade := achievement(&"first_upgrade", [condition(&"any_facility", OCCURRED, T.UPGRADE_FACILITY, &"", 1, true)], C.SETTLEMENT)
	var sewer_veteran := achievement(&"sewer_veteran", [
		condition(&"scrap", STAT, T.COLLECT_ITEM, &"rusty_scrap", 10),
		condition(&"beetles", STAT, T.KILL_ENEMY, &"sewer_beetle", 5),
		condition(&"ladder", OCCURRED, T.DISCOVER_POINT, &"sewer_ladder"),
	], C.EXPLORATION)
	var secret := achievement(&"secret_frog_hunter", [condition(&"frogs", STAT, T.KILL_ENEMY, &"frog", 3)], C.COMBAT)
	secret.hidden = true
	var plain := achievement(&"berry_picker", [condition(&"berries", STAT, T.COLLECT_ITEM, &"berry", 5)], C.COLLECTION)
	var rewarded := achievement(&"stew_tester", [condition(&"stew", STAT, T.COLLECT_ITEM, &"mushroom_stew", 1)], C.SPECIAL)
	rewarded.reward_item_ids = [&"berry"]
	rewarded.reward_amounts = [2]
	return [first_collect, scrap_hoarder, first_kill, hundred_kills, first_discovery, first_upgrade,
		sewer_veteran, secret, plain, rewarded]
