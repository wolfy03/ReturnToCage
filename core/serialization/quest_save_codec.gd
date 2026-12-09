class_name QuestSaveCodec
extends RefCounted
## Save v6 quest records: the writer, the strict reader and the inactive archive.
##
## Active record (shared.progression.quests[] for PARTY/WORLD,
## players[id].personal_progression.quests[] for PERSONAL; the owner is the
## collection's owner, never a field):
##   {quest_id, run_id, completion_count, claimed_count, completed, reported,
##    reward_claimed, progress_by_objective_id: {objective_id: int}}
##
## Archive entry (the same domain's archived_quests[]): a record that cannot be
## activated safely with the current content, kept with its evidence of
## progress and payment. It never returns to play, to a v5/v20 export or to a
## reward without an explicit mapping in a later format.
##   {quest_id, reason, source_format_version, record: <original record>}
##
## Reading separates two kinds of problem. A malformed v6 record (wrong type,
## out-of-range number, contradictory history, wrong owner domain) is an error
## and the whole save is refused: v6 data is never repaired. A well-formed
## record that the current content no longer fits (definition removed,
## objective removed or added, required amount lowered) is content drift: it is
## activated by the same rules as the v5 migration, with a warning, and the
## original goes to the archive whenever the active state cannot hold all of it.

const ARCHIVE_DEFINITION_REMOVED := "definition_removed"
const ARCHIVE_UNMAPPED_V5_ORDER := "unmapped_v5_order"
const ARCHIVE_OBJECTIVE_REMOVED := "objective_removed"
const ARCHIVE_DUPLICATE_V5_RECORD := "duplicate_v5_record"
const ARCHIVE_REASONS: Array[String] = [
	ARCHIVE_DEFINITION_REMOVED, ARCHIVE_UNMAPPED_V5_ORDER, ARCHIVE_OBJECTIVE_REMOVED, ARCHIVE_DUPLICATE_V5_RECORD,
]
const RECORD_KEYS: Array[String] = [
	"quest_id", "run_id", "completion_count", "claimed_count", "completed", "reported", "reward_claimed",
	"progress_by_objective_id",
]
const ARCHIVE_KEYS: Array[String] = ["quest_id", "reason", "source_format_version", "record"]

## Outcome of reading one v6 record.
class Read:
	extends RefCounted
	var state: QuestState = null
	var archive: Dictionary = {}
	var error: String = ""
	var warnings: PackedStringArray = PackedStringArray()

static func to_v6(state: QuestState) -> Dictionary:
	var progress: Dictionary = {}
	for objective_id in state.progress_by_objective_id:
		progress[String(objective_id)] = state.progress_by_objective_id[objective_id]
	return {
		"quest_id": String(state.quest_id),
		"run_id": state.run_id,
		"completion_count": state.completion_count,
		"claimed_count": state.claimed_count,
		"completed": state.completed,
		"reported": state.reported,
		"reward_claimed": state.reward_claimed,
		"progress_by_objective_id": progress,
	}

## Records of states sorted by quest_id, so the same state writes the same file.
static func states_to_v6(states: Dictionary) -> Array[Dictionary]:
	var ids: Array = states.keys()
	ids.sort_custom(func(left: StringName, right: StringName) -> bool: return String(left) < String(right))
	var result: Array[Dictionary] = []
	for quest_id in ids:
		result.append(to_v6(states[quest_id]))
	return result

static func archive_entry(quest_id: String, reason: String, source_version: int, record: Dictionary) -> Dictionary:
	return {"quest_id": quest_id, "reason": reason, "source_format_version": source_version, "record": normalized(record)}

## Deep copy in which integral JSON numbers (parsed as floats) are ints again,
## so an archived record writes the same text however often it is reloaded.
static func normalized(value: Variant) -> Variant:
	if value is float and is_finite(value) and value == floorf(value) and absf(value) <= 2147483647.0:
		return int(value)
	if value is Array:
		return value.map(func(item: Variant) -> Variant: return normalized(item))
	if value is Dictionary:
		var result: Dictionary = {}
		for key in value:
			result[key] = normalized(value[key])
		return result
	return value

## Reads one active record of a domain. personal: the record sits in a player's
## personal collection. label names the record in messages.
static func read_v6(raw: Variant, registry: Node, personal: bool, label: String) -> Read:
	var result := Read.new()
	result.error = structure_error(raw, label)
	if not result.error.is_empty():
		return result
	var record: Dictionary = raw
	var quest_id := StringName(record.quest_id)
	var definition := registry.get_definition(quest_id) as QuestDefinition
	if definition == null:
		result.archive = archive_entry(record.quest_id, ARCHIVE_DEFINITION_REMOVED, 6, record)
		result.warnings.append("quest definition removed; record kept inactive: %s" % label)
		return result
	if (definition.scope == QuestDefinition.Scope.PERSONAL) != personal:
		result.error = "Save v6 quest is in the wrong owner domain: %s" % label
		return result
	var saved: Dictionary = record.progress_by_objective_id
	var drift := false
	var removed := false
	var required: Dictionary[StringName, int] = {}
	for objective in definition.objectives:
		if objective != null:
			required[objective.objective_id] = objective.required_amount
	for objective_id in saved:
		if not required.has(StringName(objective_id)):
			removed = true
			result.warnings.append("quest objective removed; its progress is kept inactive: %s/%s" % [label, objective_id])
	for objective_id in required:
		if not saved.has(String(objective_id)):
			drift = true
			result.warnings.append("quest objective added; it starts at 0: %s/%s" % [label, objective_id])
	var state := QuestState.new(quest_id)
	state.initialize(definition)
	for objective_id in required:
		var value: int = int(saved.get(String(objective_id), 0))
		if value > required[objective_id]:
			drift = true
			result.warnings.append("quest progress above the current amount clamped: %s/%s" % [label, objective_id])
			value = required[objective_id]
		state.progress_by_objective_id[objective_id] = value
	state.run_id = int(record.run_id)
	state.completion_count = int(record.completion_count)
	state.claimed_count = int(record.claimed_count)
	state.completed = record.completed
	state.reported = record.reported
	state.reward_claimed = record.reward_claimed
	if removed:
		drift = true
		result.archive = archive_entry(record.quest_id, ARCHIVE_OBJECTIVE_REMOVED, 6, record)
	var met := state.objectives_met(definition)
	if state.completed != met:
		if not drift:
			result.error = "Save v6 quest completion contradicts its progress: %s" % label
			return result
		reconcile_completion(state, definition, met)
		result.warnings.append("quest completion reconciled with the current objectives: %s" % label)
	# Content drift in the report rule (STEP 5.1): a completed run saved while its
	# definition required a report, read under a definition that requires none,
	# meets its report at completion, as a run completed under that definition
	# would have. Run, totals and payment are unchanged; no fact is replayed. An
	# incomplete run is never marked reported, and a run that still needs its
	# report keeps needing it.
	if state.completed and not state.reported and not definition.report_required:
		state.reported = true
		result.warnings.append("quest report requirement removed; the completed run counts as reported: %s" % label)
	var errors := state.invariant_errors(definition)
	if not errors.is_empty():
		result.error = "Save v6 quest state is inconsistent: %s: %s" % [label, "; ".join(errors)]
		return result
	result.state = state
	return result

## Content-drift rule shared with the v5 migration. A paid run stays a finished,
## paid run: its progress is filled so it can never pay again. An unpaid run
## follows its progress; the history totals move with the current run's flag.
static func reconcile_completion(state: QuestState, definition: QuestDefinition, met: bool) -> void:
	if state.reward_claimed:
		for objective in definition.objectives:
			if objective != null:
				state.progress_by_objective_id[objective.objective_id] = objective.required_amount
		state.completed = true
		state.reported = true
		return
	var earlier := state.run_id - 1
	state.completed = met
	if not met:
		state.reported = false
	elif not state.reported:
		# Completion found by reconciliation is not a report the player made;
		# only a definition without a report requirement meets it at completion.
		state.reported = not definition.report_required
	state.completion_count = earlier + (1 if met else 0)
	state.claimed_count = earlier

## Whether a well-formed archive entry proves its record's reward was paid
## (STEP 5.1). Presence alone proves nothing. A v6 record must be structurally
## valid and show a claim (reward_claimed or claimed_count > 0); an earlier
## record (v5, run 1 only) must carry reward_claimed == true, the flag the v5
## migration itself reads as payment.
static func archive_shows_payment(raw: Variant) -> bool:
	if not read_archive(raw, "payment").is_empty():
		return false
	var record: Dictionary = raw.record
	if int(raw.source_format_version) >= 6:
		return structure_error(record, "payment").is_empty() \
			and (record.reward_claimed or int(record.claimed_count) > 0)
	return record.get("reward_claimed", false) is bool and record.reward_claimed == true

static func read_archive(raw: Variant, label: String) -> String:
	if not raw is Dictionary:
		return "Invalid Save v6 archived quest: %s" % label
	var entry: Dictionary = raw
	for key in entry:
		if not key is String or not ARCHIVE_KEYS.has(key):
			return "Unknown field in Save v6 archived quest: %s" % label
	for key in ARCHIVE_KEYS:
		if not entry.has(key):
			return "Missing field in Save v6 archived quest: %s.%s" % [label, key]
	if not entry.quest_id is String or String(entry.quest_id).is_empty() \
			or not entry.reason is String or not ARCHIVE_REASONS.has(entry.reason) \
			or not SaveData.is_integer(entry.source_format_version) \
			or int(entry.source_format_version) < 1 or int(entry.source_format_version) > 6 \
			or not entry.record is Dictionary:
		return "Invalid Save v6 archived quest: %s" % label
	return ""

## Definition-independent checks of one record: fields, types, ranges and the
## history totals. Shared by the v6 reader and the protocol v21 quest snapshot.
static func structure_error(raw: Variant, label: String) -> String:
	if not raw is Dictionary:
		return "Invalid Save v6 quest record: %s" % label
	var record: Dictionary = raw
	for key in record:
		if not key is String or not RECORD_KEYS.has(key):
			return "Unknown field in Save v6 quest record: %s" % label
	for key in RECORD_KEYS:
		if not record.has(key):
			return "Missing field in Save v6 quest record: %s.%s" % [label, key]
	if not record.quest_id is String or String(record.quest_id).is_empty():
		return "Invalid Save v6 quest id: %s" % label
	for key in ["run_id", "completion_count", "claimed_count"]:
		var value: Variant = record[key]
		if not SaveData.is_integer(value) or int(value) < (1 if key == "run_id" else 0) \
				or int(value) > QuestObjectiveDefinition.MAX_AMOUNT:
			return "Invalid Save v6 quest %s: %s" % [key, label]
	for key in ["completed", "reported", "reward_claimed"]:
		if not record[key] is bool:
			return "Invalid Save v6 quest %s: %s" % [key, label]
	if not record.progress_by_objective_id is Dictionary:
		return "Invalid Save v6 quest progress: %s" % label
	for objective_id in record.progress_by_objective_id:
		var value: Variant = record.progress_by_objective_id[objective_id]
		if not objective_id is String or String(objective_id).is_empty() or not SaveData.is_integer(value) \
				or int(value) < 0 or int(value) > QuestObjectiveDefinition.MAX_AMOUNT:
			return "Invalid Save v6 quest progress: %s/%s" % [label, objective_id]
	# History is checked against the record alone, before any content is read.
	var run := int(record.run_id)
	var completions := int(record.completion_count)
	var claims := int(record.claimed_count)
	if record.reported and not record.completed:
		return "Save v6 quest reported before completion: %s" % label
	if record.reward_claimed and not (record.completed and record.reported):
		return "Save v6 quest reward claimed before completion and report: %s" % label
	if completions != run - 1 + (1 if record.completed else 0) or claims != run - 1 + (1 if record.reward_claimed else 0):
		return "Save v6 quest history totals disagree with run %d: %s" % [run, label]
	return ""
