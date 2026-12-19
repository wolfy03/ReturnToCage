class_name QuestStateSnapshot
extends RefCounted
## Protocol v21 quest snapshot: one owner domain's whole quest record, the same
## shape Save v6 writes (QuestSaveCodec.to_v6) — run, totals, completion,
## report, claim and progress keyed by objective_id — plus its identity and
## owner+quest revision. Archived records never travel. The receiver validates
## it as strictly as the v6 reader validates a file, except that the wire has
## no content drift: the progress keys must be exactly the definition's
## objectives and completion must match the progress.

var quest_id: StringName = &""
var scope: QuestDefinition.Scope = QuestDefinition.Scope.PARTY
var owner_player_id: StringName = &""
var revision: int = 0
## Validated v6 record (QuestSaveCodec.RECORD_KEYS).
var record: Dictionary = {}
var error_message: String = ""

func to_payload() -> Dictionary:
	return {
		"quest_id": String(quest_id),
		"scope": int(scope),
		"owner_player_id": String(owner_player_id),
		"revision": revision,
		"record": record.duplicate(true),
	}

## Index view of the progress in definition order (HUD and tests).
func progress_view(definition: QuestDefinition) -> PackedInt32Array:
	var result := PackedInt32Array()
	for objective in definition.objectives:
		result.append(int(record.get("progress_by_objective_id", {}).get(String(objective.objective_id), 0)))
	return result

static func from_state(
	definition: QuestDefinition,
	state: QuestState,
	owner: StringName,
	p_revision: int
) -> QuestStateSnapshot:
	var result := QuestStateSnapshot.new()
	result.quest_id = definition.id
	result.scope = definition.scope
	result.owner_player_id = owner if definition.scope == QuestDefinition.Scope.PERSONAL else &""
	result.revision = p_revision
	result.record = QuestSaveCodec.to_v6(state)
	return result

static func from_payload(payload: Dictionary, registry: Node, expected_personal_owner: StringName = &"") -> QuestStateSnapshot:
	var result := QuestStateSnapshot.new()
	if payload.size() != 5:
		result.error_message = "Invalid quest snapshot fields"
		return result
	for key in ["quest_id", "owner_player_id"]:
		if not payload.get(key, null) is String and not payload.get(key, null) is StringName:
			result.error_message = "Invalid quest snapshot identity"
			return result
	if not payload.get("scope", null) is int or not payload.get("revision", null) is int or not payload.get("record", null) is Dictionary:
		result.error_message = "Invalid quest snapshot fields"
		return result
	result.quest_id = StringName(payload["quest_id"])
	result.owner_player_id = StringName(payload["owner_player_id"])
	result.revision = payload["revision"]
	var raw_scope: int = payload["scope"]
	var definition := registry.get_definition(result.quest_id) as QuestDefinition
	if definition == null:
		# Same protocol, other content: the host ships a quest this build lacks.
		result.error_message = "The host's quest content differs from this game (%s)" % String(result.quest_id).left(64)
		return result
	if raw_scope < QuestDefinition.Scope.PERSONAL or raw_scope > QuestDefinition.Scope.WORLD \
			or raw_scope != int(definition.scope) or result.revision < 0:
		result.error_message = "Invalid quest snapshot definition"
		return result
	result.scope = raw_scope as QuestDefinition.Scope
	if result.scope == QuestDefinition.Scope.PERSONAL:
		if result.owner_player_id.is_empty() or (not expected_personal_owner.is_empty() and result.owner_player_id != expected_personal_owner):
			result.error_message = "Invalid personal quest snapshot owner"
			return result
	elif not result.owner_player_id.is_empty():
		result.error_message = "Shared quest snapshot cannot have an owner"
		return result
	var record: Dictionary = payload["record"]
	var structure := QuestSaveCodec.structure_error(record, String(result.quest_id))
	if not structure.is_empty() or String(record.quest_id) != String(result.quest_id):
		result.error_message = "Invalid quest snapshot record"
		return result
	var objective_ids: Array[String] = []
	for objective in definition.objectives:
		objective_ids.append(String(objective.objective_id))
	var progress: Dictionary = record.progress_by_objective_id
	if progress.size() != objective_ids.size():
		result.error_message = "Invalid quest snapshot progress"
		return result
	for objective_id in objective_ids:
		if not progress.has(objective_id):
			result.error_message = "Invalid quest snapshot progress"
			return result
	var state := QuestState.new(result.quest_id)
	state.initialize(definition)
	state.apply_record(record)
	var errors := state.invariant_errors(definition)
	if not errors.is_empty():
		result.error_message = "Inconsistent quest snapshot: %s" % "; ".join(errors)
		return result
	result.record = QuestSaveCodec.to_v6(state)
	return result
