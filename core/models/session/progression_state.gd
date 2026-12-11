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
## Save v6 archive entries of shared quests the current content cannot activate
## (QuestSaveCodec). Original entries remain in Save v6 as historical evidence.
var archived_shared_quests: Array[Dictionary] = []
var _quest_revisions: Dictionary[String, int] = {}
## Client mirror: newest achievement revision accepted per owner.
var _achievement_revisions: Dictionary[StringName, int] = {}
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
	archived_shared_quests.clear()
	_quest_revisions.clear()
	_achievement_revisions.clear()
	unlocked_regions = start.unlocked_regions.duplicate()
	unlocked_exits = start.unlocked_exits.duplicate()
	unlocked_flags = start.unlocked_flags.duplicate()
	discovered_escape_points = start.discovered_escape_points.duplicate()
	shared_revision = 0
	_applying_shared_snapshot = false

## Quest records a Save v5 file cannot hold (a later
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

## Save v6 shared progression: every shared quest with its run history, the
## archive, and the shared unlocks. Unlike the v5 export it refuses nothing.
func to_save_dict_v6() -> Dictionary:
	return {
		"quests": QuestSaveCodec.states_to_v6(shared_quest_states),
		"archived_quests": archived_shared_quests.duplicate(true),
		"unlocked_regions": SaveData.strings(unlocked_regions),
		"unlocked_exits": SaveData.strings(unlocked_exits),
		"unlocked_flags": SaveData.strings(unlocked_flags),
		"discovered_escape_points": SaveData.strings(discovered_escape_points),
	}

## Save v6 personal progression of one player.
func personal_to_save_dict_v6(player_id: StringName) -> Dictionary:
	var personal := get_personal_progression(player_id)
	if personal == null:
		return {"quests": [], "archived_quests": [], "achievements": AchievementSaveCodec.empty()}
	return {
		"quests": QuestSaveCodec.states_to_v6(personal.quest_states),
		"archived_quests": personal.archived_quests.duplicate(true),
		"achievements": AchievementSaveCodec.to_v6(personal.achievements),
	}

const V6_SHARED_KEYS: Array[String] = [
	"quests", "archived_quests", "unlocked_regions", "unlocked_exits", "unlocked_flags", "discovered_escape_points",
]
const V6_PERSONAL_KEYS: Array[String] = ["quests", "archived_quests", "achievements"]

## Strict Save v6 reader for the shared domain. Returns [warnings, error]; a
## non-empty error means the data is malformed and nothing may be applied.
func restore_v6(data: Dictionary, registry: Node) -> Array:
	var warnings := PackedStringArray()
	var section_error := _v6_section_error(data, V6_SHARED_KEYS, "shared progression")
	if not section_error.is_empty():
		return [warnings, section_error]
	for key in ["unlocked_regions", "unlocked_exits", "unlocked_flags", "discovered_escape_points"]:
		for value in data[key]:
			if not value is String or String(value).is_empty():
				return [warnings, "Invalid Save v6 shared progression %s" % key]
	_applying_shared_snapshot = true
	shared_quest_states.clear()
	personal_progression.clear()
	archived_shared_quests.clear()
	_quest_revisions.clear()
	_achievement_revisions.clear()
	var error := _read_v6_quests(data, registry, false, "shared", shared_quest_states, archived_shared_quests, warnings)
	if error.is_empty():
		unlocked_regions = SaveData.names(data, "unlocked_regions", warnings)
		unlocked_exits = SaveData.names(data, "unlocked_exits", warnings)
		unlocked_flags = SaveData.names(data, "unlocked_flags", warnings)
		discovered_escape_points = SaveData.names(data, "discovered_escape_points", warnings)
	shared_revision = 0
	_applying_shared_snapshot = false
	return [warnings, error]

## Strict Save v6 reader for one player's personal domain: quests, archive and
## achievements. Returns [warnings, error].
func restore_personal_v6(player_id: StringName, data: Dictionary, registry: Node) -> Array:
	var warnings := PackedStringArray()
	if player_id.is_empty():
		return [warnings, "invalid personal progression owner"]
	var section_error := _v6_section_error(data, V6_PERSONAL_KEYS, "personal progression of %s" % player_id)
	if not section_error.is_empty():
		return [warnings, section_error]
	var personal := ensure_personal_progression(player_id)
	personal.quest_states.clear()
	personal.archived_quests.clear()
	personal.achievements = null
	var error := _read_v6_quests(data, registry, true, String(player_id), personal.quest_states, personal.archived_quests, warnings)
	if not error.is_empty():
		return [warnings, error]
	var achievements := AchievementSaveCodec.read_v6(data.achievements, player_id)
	if not String(achievements[1]).is_empty():
		return [warnings, achievements[1]]
	personal.achievements = achievements[0]
	return [warnings, ""]

func _v6_section_error(data: Dictionary, keys: Array[String], label: String) -> String:
	for key in data:
		if not key is String or not keys.has(key):
			return "Unknown field in Save v6 %s: %s" % [label, key]
	for key in keys:
		var value: Variant = data.get(key, null)
		var valid := value is Dictionary if key == "achievements" else value is Array
		if not valid:
			return "Invalid Save v6 %s: %s" % [label, key]
	return ""

func _read_v6_quests(data: Dictionary, registry: Node, personal: bool, owner_label: String,
		states: Dictionary[StringName, QuestState], archive: Array[Dictionary], warnings: PackedStringArray) -> String:
	# A duplicate quest id is malformed v6 data, even when a copy is archived.
	var seen: Dictionary[String, bool] = {}
	for raw in data.quests:
		var label := "%s/%s" % [owner_label, raw.get("quest_id", "?") if raw is Dictionary else "?"]
		var read := QuestSaveCodec.read_v6(raw, registry, personal, label)
		if not read.error.is_empty():
			return read.error
		if seen.has(raw.quest_id):
			return "Duplicate Save v6 quest record: %s" % label
		seen[raw.quest_id] = true
		warnings.append_array(read.warnings)
		if read.state != null:
			states[read.state.quest_id] = read.state
		if not read.archive.is_empty():
			archive.append(read.archive)
	for index in data.archived_quests.size():
		var error := QuestSaveCodec.read_archive(data.archived_quests[index], "%s/archived[%d]" % [owner_label, index])
		if not error.is_empty():
			return error
		archive.append(QuestSaveCodec.normalized(data.archived_quests[index]))
	_restore_archived_repeats(registry, personal, states, archive, warnings)
	return ""

## Only a definition-removed v6 entry represents a formerly active run.
## Preserve the archive as evidence. An active record always takes precedence.
func _restore_archived_repeats(registry: Node, personal: bool, states: Dictionary[StringName, QuestState],
		archive: Array[Dictionary], warnings: PackedStringArray) -> void:
	var candidates: Dictionary[StringName, Dictionary] = {}
	var conflicts: Dictionary[StringName, bool] = {}
	for entry in archive:
		var id := StringName(entry.quest_id)
		if states.has(id) or int(entry.source_format_version) != 6 \
				or entry.reason != QuestSaveCodec.ARCHIVE_DEFINITION_REMOVED:
			continue
		var definition := registry.get_definition(id) as QuestDefinition
		if definition == null or not definition.repeatable or personal != (definition.scope == QuestDefinition.Scope.PERSONAL):
			continue
		var record: Dictionary = entry.record
		if record.get("quest_id") != entry.quest_id or not QuestSaveCodec.structure_error(record, entry.quest_id).is_empty():
			conflicts[id] = true
			continue
		var prior: Dictionary = candidates.get(id, {})
		# An archive can contain older copies; select the highest known run once.
		if prior.is_empty() or int(prior.run_id) < int(record.run_id):
			candidates[id] = record
	for entry in archive:
		var id := StringName(entry.quest_id)
		if not candidates.has(id) or int(entry.source_format_version) != 6 \
				or entry.reason != QuestSaveCodec.ARCHIVE_DEFINITION_REMOVED:
			continue
		var record: Dictionary = entry.record
		var candidate: Dictionary = candidates[id]
		if SaveData.is_integer(record.get("run_id")) and int(record.run_id) == int(candidate.run_id) and record != candidate:
			conflicts[id] = true
	for id in candidates:
		if conflicts.has(id):
			warnings.append("Conflicting archived quest history: %s" % id)
			continue
		var record := candidates[id]
		var state: QuestState
		if record.reward_claimed:
			# Closed history contains no unfinished objective or unclaimed right.
			# Keep its verified counters even when objective requirements changed.
			var definition := registry.get_definition(id) as QuestDefinition
			state = QuestState.new(id)
			state.initialize(definition)
			state.apply_record(record)
			QuestSaveCodec.reconcile_completion(state, definition, true)
		else:
			var read := QuestSaveCodec.read_v6(record, registry, personal, String(id))
			if read.state == null or QuestSaveCodec.to_v6(read.state).progress_by_objective_id != record.progress_by_objective_id:
				warnings.append("Archived quest history cannot safely resume: %s" % id)
				continue
			state = read.state
		states[id] = state
		warnings.append("Archived repeatable quest resumed: %s, run %d" % [id, state.run_id])

func restore(data: Dictionary, registry: Node) -> PackedStringArray:
	var errors := PackedStringArray()
	_applying_shared_snapshot = true
	shared_quest_states.clear()
	personal_progression.clear()
	archived_shared_quests.clear()
	_quest_revisions.clear()
	_achievement_revisions.clear()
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

## Whether the archive of quest_id's owner domain proves an earlier payment of
## it: player_id's personal archive for a PERSONAL quest, the shared archive for
## PARTY/WORLD. Archives never move between domains or quest ids.
func archived_reward_paid(quest_id: StringName, player_id: StringName, personal: bool) -> bool:
	for entry in _quest_archive(player_id, personal):
		if entry.get("quest_id") is String and entry.quest_id == String(quest_id) \
				and QuestSaveCodec.archive_shows_payment(entry):
			return true
	return false

func has_archived_quest(quest_id: StringName, player_id: StringName, personal: bool) -> bool:
	for entry in _quest_archive(player_id, personal):
		if entry.get("quest_id") == String(quest_id):
			return true
	return false

func _quest_archive(player_id: StringName, personal: bool) -> Array[Dictionary]:
	if not personal:
		return archived_shared_quests
	var owner := get_personal_progression(player_id)
	return owner.archived_quests if owner != null else []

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

func achievement_revision(owner_player_id: StringName) -> int:
	return _achievement_revisions.get(owner_player_id, -1)

func accept_achievement_revision(owner_player_id: StringName, revision: int) -> bool:
	if revision <= achievement_revision(owner_player_id):
		return false
	_achievement_revisions[owner_player_id] = revision
	return true

static func _revision_key(quest_id: StringName, owner_player_id: StringName) -> String:
	return "%s\u001f%s" % [owner_player_id, quest_id]
