class_name ProgressionState
extends RefCounted

signal shared_changed(revision: int)

var shared_quest_states: Dictionary[StringName, QuestState] = {}
# Existing PARTY quest compatibility facade. Save v4 persists this shared
# collection separately from per-player PERSONAL quest state.
var quest_states: Dictionary[StringName, QuestState]:
	get:
		return shared_quest_states
var personal_progression: Dictionary[StringName, PersonalProgressionState] = {}
var _quest_revisions: Dictionary[String, int] = {}
var _unlocked_regions: Array[StringName] = []
var unlocked_regions: Array[StringName]:
	get: return _unlocked_regions if _can_mutate_shared() else _unlocked_regions.duplicate()
	set(value):
		if _can_mutate_shared(): _unlocked_regions = value
var _unlocked_exits: Array[StringName] = []
var unlocked_exits: Array[StringName]:
	get: return _unlocked_exits if _can_mutate_shared() else _unlocked_exits.duplicate()
	set(value):
		if _can_mutate_shared(): _unlocked_exits = value
var _unlocked_flags: Array[StringName] = []
var unlocked_flags: Array[StringName]:
	get: return _unlocked_flags if _can_mutate_shared() else _unlocked_flags.duplicate()
	set(value):
		if _can_mutate_shared(): _unlocked_flags = value
var _discovered_escape_points: Array[StringName] = []
var discovered_escape_points: Array[StringName]:
	get: return _discovered_escape_points if _can_mutate_shared() else _discovered_escape_points.duplicate()
	set(value):
		if _can_mutate_shared(): _discovered_escape_points = value
var shared_revision: int = 0
var _applying_shared_snapshot: bool = false
var _mutation_guard: Callable

func set_mutation_guard(guard: Callable) -> void:
	_mutation_guard = guard

func reset(start: GameStartDefinition) -> void:
	_applying_shared_snapshot = true
	shared_quest_states.clear()
	personal_progression.clear()
	_quest_revisions.clear()
	unlocked_regions = start.unlocked_regions.duplicate()
	unlocked_exits = start.unlocked_exits.duplicate()
	unlocked_flags = start.unlocked_flags.duplicate()
	discovered_escape_points = start.discovered_escape_points.duplicate()
	shared_revision = 0
	_applying_shared_snapshot = false

## Quest records a Save v5 file or a protocol v20 snapshot cannot hold (a later
## run, a pending report, history beyond the current run). Owner "" is shared.
## Saving or exporting must stop while this is not empty: writing the v5 record
## anyway would silently drop that state.
func v5_unrepresentable_quests() -> PackedStringArray:
	var result := PackedStringArray()
	for quest_id in shared_quest_states:
		if not shared_quest_states[quest_id].is_v5_representable():
			result.append(String(quest_id))
	for player_id in personal_progression:
		for quest_id in personal_progression[player_id].quest_states:
			if not personal_progression[player_id].quest_states[quest_id].is_v5_representable():
				result.append("%s/%s" % [player_id, quest_id])
	return result

## Achievement records exist only in memory until Save v6; a non-empty one
## blocks save and export like unrepresentable quest history.
func v5_unrepresentable_achievements() -> PackedStringArray:
	var result := PackedStringArray()
	for player_id in personal_progression:
		var record := personal_progression[player_id].achievements
		if record != null and not record.is_empty():
			result.append(String(player_id))
	return result

func has_v5_export_blockers() -> bool:
	return not v5_unrepresentable_quests().is_empty() or not v5_unrepresentable_achievements().is_empty()

func _v5_export_blocked(states: Array) -> bool:
	for state: QuestState in states:
		if not state.is_v5_representable():
			push_error("Quest %s has run history Save v5 cannot hold; export refused" % state.quest_id)
			return true
	return false

func to_save_dict() -> Dictionary:
	if _v5_export_blocked(shared_quest_states.values()):
		return {}
	var quests: Array[Dictionary] = []
	for state in shared_quest_states.values():
		quests.append(state.to_dict())
	return {
		"quests": quests, "unlocked_regions": SaveData.strings(unlocked_regions),
		"unlocked_exits": SaveData.strings(unlocked_exits), "unlocked_flags": SaveData.strings(unlocked_flags),
		"discovered_escape_points": SaveData.strings(discovered_escape_points)
	}

func personal_to_save_dict(player_id: StringName) -> Dictionary:
	var quests: Array[Dictionary] = []
	var personal := get_personal_progression(player_id)
	if personal == null:
		return {"quests": quests}
	if _v5_export_blocked(personal.quest_states.values()):
		return {}
	if personal.achievements != null and not personal.achievements.is_empty():
		push_error("Player %s has achievement records Save v5 cannot hold; export refused" % player_id)
		return {}
	var quest_ids: Array = personal.quest_states.keys()
	quest_ids.sort()
	for quest_id in quest_ids:
		quests.append(personal.quest_states[quest_id].to_dict())
	return {"quests": quests}

func restore(data: Dictionary, registry: Node) -> PackedStringArray:
	var errors := PackedStringArray()
	_applying_shared_snapshot = true
	shared_quest_states.clear()
	personal_progression.clear()
	_quest_revisions.clear()
	for raw in SaveData.array(data, "quests", errors):
		if not raw is Dictionary:
			errors.append("invalid quest record in save")
			continue
		var quest_id := StringName(SaveData.text_value(raw, "quest_id", "", errors))
		var definition := registry.get_definition(quest_id) as QuestDefinition
		if definition == null:
			errors.append("unknown quest in save: %s" % quest_id)
			continue
		var state := QuestState.new(quest_id)
		state.initialize(definition)
		var progress: Array = SaveData.array(raw, "progress", errors)
		if progress.size() != state.progress.size():
			errors.append("quest progress length differs in save: %s" % quest_id)
		for index in mini(progress.size(), state.progress.size()):
			if not SaveData.is_integer(progress[index]):
				errors.append("invalid quest progress in save: %s[%d], expected bounded integer" % [quest_id, index])
				continue
			var raw_progress: int = int(progress[index])
			var clamped := clampi(raw_progress, 0, definition.objectives[index].required_amount)
			state.set_index_progress(index, clamped)
			if clamped != raw_progress:
				errors.append("quest progress clamped in save: %s[%d] from %d to %d" % [quest_id, index, raw_progress, clamped])
		var completed := SaveData.boolean(raw, "completed", false, errors)
		var reward_claimed := SaveData.boolean(raw, "reward_claimed", false, errors)
		if not reward_claimed:
			var complete := state.objectives_met(definition)
			if complete != completed:
				errors.append("quest completion reconciled with objectives: %s" % quest_id)
			completed = complete
		state.adopt_v5_flags(completed, reward_claimed)
		# The shared save collection may contain only PARTY/WORLD quest state.
		if definition.scope != QuestDefinition.Scope.PERSONAL:
			shared_quest_states[quest_id] = state
		else:
			errors.append("personal quest ignored in shared progression: %s" % quest_id)
	unlocked_regions = SaveData.names(data, "unlocked_regions", errors)
	unlocked_exits = SaveData.names(data, "unlocked_exits", errors)
	unlocked_flags = SaveData.names(data, "unlocked_flags", errors)
	discovered_escape_points = SaveData.names(data, "discovered_escape_points", errors)
	shared_revision = 0
	_applying_shared_snapshot = false
	return errors

func restore_personal(player_id: StringName, data: Dictionary, registry: Node) -> PackedStringArray:
	var errors := PackedStringArray()
	if player_id.is_empty():
		return PackedStringArray(["invalid personal progression owner"])
	var personal := ensure_personal_progression(player_id)
	personal.quest_states.clear()
	for raw in SaveData.array(data, "quests", errors):
		if not raw is Dictionary:
			errors.append("invalid personal quest record in save")
			continue
		var quest_id := StringName(SaveData.text_value(raw, "quest_id", "", errors))
		var definition := registry.get_definition(quest_id) as QuestDefinition
		if definition == null or definition.scope != QuestDefinition.Scope.PERSONAL:
			errors.append("unknown or non-personal quest in personal save: %s" % quest_id)
			continue
		if personal.quest_states.has(quest_id):
			errors.append("duplicate personal quest ignored: %s" % quest_id)
			continue
		var state := QuestState.new(quest_id)
		state.initialize(definition)
		var progress: Array = SaveData.array(raw, "progress", errors)
		if progress.size() != state.progress.size():
			errors.append("personal quest progress length differs in save: %s" % quest_id)
		for index in mini(progress.size(), state.progress.size()):
			if not SaveData.is_integer(progress[index]):
				errors.append("invalid personal quest progress in save: %s[%d]" % [quest_id, index])
				continue
			var raw_progress := int(progress[index])
			var clamped := clampi(raw_progress, 0, definition.objectives[index].required_amount)
			state.set_index_progress(index, clamped)
			if clamped != raw_progress:
				errors.append("personal quest progress clamped in save: %s[%d]" % [quest_id, index])
		var completed := SaveData.boolean(raw, "completed", false, errors)
		var reward_claimed := SaveData.boolean(raw, "reward_claimed", false, errors)
		if not reward_claimed:
			var complete := state.objectives_met(definition)
			if complete != completed:
				errors.append("personal quest completion reconciled with objectives: %s" % quest_id)
			completed = complete
		state.adopt_v5_flags(completed, reward_claimed)
		personal.quest_states[quest_id] = state
	return errors

## Adds shared unlocks once each. Returns true if anything was new; the caller
## publishes the change with mark_shared_changed() at its publication point.
func grant_unlocks(regions: Array[StringName], exits: Array[StringName], flags: Array[StringName]) -> bool:
	if not _can_mutate_shared():
		return false
	var changed := false
	for pair in [[_unlocked_regions, regions], [_unlocked_exits, exits], [_unlocked_flags, flags]]:
		var target: Array[StringName] = pair[0]
		for value: StringName in pair[1]:
			if not target.has(value):
				target.append(value)
				changed = true
	return changed

func mark_shared_changed() -> int:
	if not _can_mutate_shared():
		return shared_revision
	shared_revision += 1
	shared_changed.emit(shared_revision)
	return shared_revision

func apply_shared_network_mirror(snapshot: SharedProgressionSnapshot) -> bool:
	if snapshot == null or not snapshot.error_message.is_empty() or snapshot.revision <= shared_revision:
		return false
	_applying_shared_snapshot = true
	unlocked_regions = snapshot.unlocked_regions.duplicate()
	unlocked_exits = snapshot.unlocked_exits.duplicate()
	unlocked_flags = snapshot.unlocked_flags.duplicate()
	discovered_escape_points = snapshot.discovered_escape_points.duplicate()
	shared_revision = snapshot.revision
	_applying_shared_snapshot = false
	shared_changed.emit(shared_revision)
	return true

func _can_mutate_shared() -> bool:
	return _applying_shared_snapshot or not _mutation_guard.is_valid() or bool(_mutation_guard.call())

func ensure_personal_progression(player_id: StringName) -> PersonalProgressionState:
	if player_id.is_empty():
		return null
	var result: PersonalProgressionState = personal_progression.get(player_id)
	if result == null:
		result = PersonalProgressionState.new(player_id)
		personal_progression[player_id] = result
	return result

func get_personal_progression(player_id: StringName) -> PersonalProgressionState:
	return personal_progression.get(player_id)

func get_quest_state(quest_id: StringName, player_id: StringName, registry: Node) -> QuestState:
	var definition := registry.get_definition(quest_id) as QuestDefinition
	if definition == null:
		return null
	if definition.scope == QuestDefinition.Scope.PERSONAL:
		var personal := get_personal_progression(player_id)
		return personal.quest_states.get(quest_id) if personal != null else null
	return shared_quest_states.get(quest_id)

func set_quest_state(quest_id: StringName, player_id: StringName, state: QuestState, registry: Node) -> bool:
	var definition := registry.get_definition(quest_id) as QuestDefinition
	if definition == null or state == null:
		return false
	if definition.scope == QuestDefinition.Scope.PERSONAL:
		var personal := ensure_personal_progression(player_id)
		if personal == null:
			return false
		personal.quest_states[quest_id] = state
	else:
		shared_quest_states[quest_id] = state
	return true

func quest_states_for(definition: QuestDefinition, player_id: StringName = &"") -> Dictionary:
	if definition != null and definition.scope == QuestDefinition.Scope.PERSONAL:
		var personal := get_personal_progression(player_id)
		return personal.quest_states if personal != null else {}
	return shared_quest_states

func bump_quest_revision(quest_id: StringName, owner_player_id: StringName = &"") -> int:
	var key := _revision_key(quest_id, owner_player_id)
	var revision: int = _quest_revisions.get(key, 0) + 1
	_quest_revisions[key] = revision
	return revision

func quest_revision(quest_id: StringName, owner_player_id: StringName = &"") -> int:
	return _quest_revisions.get(_revision_key(quest_id, owner_player_id), 0)

func accept_quest_revision(quest_id: StringName, owner_player_id: StringName, revision: int) -> bool:
	var key := _revision_key(quest_id, owner_player_id)
	if revision <= _quest_revisions.get(key, -1):
		return false
	_quest_revisions[key] = revision
	return true

static func _revision_key(quest_id: StringName, owner_player_id: StringName) -> String:
	return "%s\u001f%s" % [owner_player_id, quest_id]
