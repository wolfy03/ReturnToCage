class_name QuestDomainHarness
extends RefCounted
## Isolated authoritative quest domain for tests: its own ProgressionState,
## settlement storage and player bags, fixture content laid over ContentRegistry
## (nothing is registered), and a QuestSystem with extended rules unless asked
## otherwise. GameSession's live models are never touched. Call dispose().

var registry: ContentOverlayRegistry
var progression: ProgressionState
var settlement: SettlementState
var players: Dictionary[StringName, PlayerState] = {}
var system: QuestSystem
var achievements: AchievementSystem
## Fixed clock for achievement unlock times; tests advance it explicitly.
var now: int = 1_800_000_000
var mutations: Array[Array] = [] # [quest_id, scope, owner, revision] per quest_mutated

func _init(definitions: Array[ContentDefinition], player_ids: Array[StringName] = [&"player_a", &"player_b", &"player_c"],
		extended: bool = true) -> void:
	registry = ContentOverlayRegistry.new(ContentRegistry, definitions)
	var start := ContentRegistry.get_definition(GameSession.DEFAULT_START_ID) as GameStartDefinition
	progression = ProgressionState.new()
	progression.reset(start)
	settlement = SettlementState.new(Callable(ContentRegistry, "get_item"))
	settlement.reset(start, ContentRegistry)
	for player_id in player_ids:
		progression.ensure_personal_progression(player_id)
		var state := PlayerState.new(Callable(ContentRegistry, "get_item"))
		state.reset(start, ContentRegistry)
		players[player_id] = state
	system = QuestSystem.new(progression, settlement, registry, Callable(self, "player_state"), extended)
	achievements = AchievementSystem.new(progression, registry, Callable(self, "player_state"), Callable(self, "clock"))
	system.quest_mutated.connect(func(id: StringName, scope: int, owner: StringName, revision: int) -> void:
		mutations.append([id, scope, owner, revision]))

func clock() -> int:
	return now

func player_state(player_id: StringName) -> PlayerState:
	return players.get(player_id)

func state(quest_id: StringName, player_id: StringName = &"") -> QuestState:
	return progression.get_quest_state(quest_id, player_id, registry)

func event(type: QuestObjectiveDefinition.ObjectiveType, actor: StringName, target: StringName, amount: int = 1) -> Dictionary[QuestState, int]:
	var changes := system.apply_gameplay_event(GameplayEvent.new(type, actor, target, amount))
	system.publish_event_changes(changes, actor)
	return changes

## Delivers one approved event to the achievement domain only and publishes it.
func achieve(type: QuestObjectiveDefinition.ObjectiveType, actor: StringName, target: StringName, amount: int = 1) -> AchievementSystem.Changes:
	var changes := achievements.apply_gameplay_event(GameplayEvent.new(type, actor, target, amount))
	achievements.publish_changes(changes)
	return changes

func milo(actor: StringName) -> QuestInteractionContext:
	return QuestInteractionContext.new(&"milo", actor)

func dispose() -> void:
	system = null
	achievements = null
	players.clear()
	if registry != null:
		registry.free()
		registry = null
