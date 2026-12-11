class_name QuestState
extends RefCounted
## Runtime state of one quest for one owner domain: a player for PERSONAL, the
## shared world for PARTY/WORLD. One object holds that owner's whole history of
## the quest; accepting the next run of a repeatable quest resets the current
## run in place (the object is never replaced, so mirrors and listeners keep it).
##
## Current run:  progress_by_objective_id, completed, reported, reward_claimed.
## History:      run_id, completion_count, claimed_count.
## The active stage is derived from progress, never stored.

signal changed

var quest_id: StringName
## Canonical progress of the current run, keyed by the stable objective_id.
var progress_by_objective_id: Dictionary[StringName, int] = {}
## All objectives of the current run are met.
var completed: bool = false
## The current run's report requirement is met. Quests that need no report meet
## it at completion.
var reported: bool = false
## The current run's reward was paid.
var reward_claimed: bool = false
## 1-based number of the current run for this owner and quest.
var run_id: int = 1
## Runs whose objectives were completed / whose reward was paid, all time.
var completion_count: int = 0
var claimed_count: int = 0

## Read-only index view of the current run in definition order. Save v5 export
## and the HUD read it (Save v6 and the protocol v21 snapshot use the map). Writes go through
## set_index_progress()/load_index_progress(), which address the canonical map.
var progress: PackedInt32Array:
	get:
		var result := PackedInt32Array()
		for objective_id in _objective_ids:
			result.append(progress_by_objective_id.get(objective_id, 0))
		return result
	set(_value):
		push_error("QuestState.progress is a read-only view of %s; use set_index_progress()" % quest_id)

var _objective_ids: Array[StringName] = []
var _reward_claiming: bool = false

func _init(p_quest_id: StringName = &"") -> void:
	quest_id = p_quest_id

## Fresh first run for definition.
func initialize(definition: QuestDefinition) -> void:
	_objective_ids.clear()
	progress_by_objective_id.clear()
	for objective in definition.objectives:
		var objective_id := objective.objective_id if objective != null else &""
		if objective_id.is_empty() or progress_by_objective_id.has(objective_id):
			push_error("%s: quest objectives need unique non-empty objective_id values" % definition.id)
			continue
		_objective_ids.append(objective_id)
		progress_by_objective_id[objective_id] = 0
	completed = false
	reported = false
	reward_claimed = false
	_reward_claiming = false
	run_id = 1
	completion_count = 0
	claimed_count = 0

func objective_progress(objective_id: StringName) -> int:
	return progress_by_objective_id.get(objective_id, 0)

## Index adapter for v5/v20 data (definition order). Returns false for an index
## the definition does not have.
func set_index_progress(index: int, value: int) -> bool:
	if index < 0 or index >= _objective_ids.size():
		return false
	progress_by_objective_id[_objective_ids[index]] = value
	return true

func load_index_progress(values: PackedInt32Array) -> void:
	for index in mini(values.size(), _objective_ids.size()):
		set_index_progress(index, values[index])

## Install the current-run flags of a v5 save or v20 snapshot. Those formats
## know only the current run, so the history is the smallest one they prove:
## run 1, one completion if completed, one claim if claimed, and a completed run
## counts as reported (the pre-report rules let it be claimed).
func adopt_v5_flags(p_completed: bool, p_reward_claimed: bool) -> void:
	completed = p_completed
	reward_claimed = p_reward_claimed
	reported = p_completed
	run_id = 1
	completion_count = 1 if p_completed else 0
	claimed_count = 1 if p_reward_claimed else 0
	_reward_claiming = false

func objectives_met(definition: QuestDefinition) -> bool:
	for objective in definition.objectives:
		if objective != null and objective_progress(objective.objective_id) < objective.required_amount:
			return false
	return true

## The lowest stage that still has an unmet objective, or definition.stage_count()
## when every objective is met.
func active_stage(definition: QuestDefinition) -> int:
	var stage := definition.stage_count()
	for objective in definition.objectives:
		if objective != null and objective.stage < stage and objective_progress(objective.objective_id) < objective.required_amount:
			stage = objective.stage
	return stage

## Applies one approved event to the active stage only. The stage is fixed before
## the event is applied, so an event that finishes stage n never advances stage
## n+1. Every matching objective of that stage advances (same type and target
## may appear twice). Returns true only when progress actually changed.
func apply_event(definition: QuestDefinition, objective_type: QuestObjectiveDefinition.ObjectiveType,
		target_id: StringName, amount: int = 1, notify: bool = true, requires_report: bool = false) -> bool:
	if completed or amount <= 0:
		return false
	var stage := active_stage(definition)
	var updated := false
	for objective in definition.objectives:
		if objective == null or objective.stage != stage or objective.type != objective_type or objective.target_id != target_id:
			continue
		var current := objective_progress(objective.objective_id)
		var remaining := objective.required_amount - current
		if remaining > 0:
			progress_by_objective_id[objective.objective_id] = current + mini(amount, remaining)
			updated = true
	if not updated:
		return false
	if objectives_met(definition):
		completed = true
		reported = not requires_report
		completion_count = mini(completion_count + 1, QuestObjectiveDefinition.MAX_AMOUNT)
	if notify:
		changed.emit()
	return true

## Marks the completed current run as reported. Callers validate the NPC context.
func mark_reported() -> bool:
	if not completed or reported:
		return false
	reported = true
	return true

func begin_reward_claim() -> bool:
	if not completed or not reported or reward_claimed or _reward_claiming:
		return false
	_reward_claiming = true
	return true

func finish_reward_claim(success: bool) -> void:
	if success:
		reward_claimed = true
		claimed_count = mini(claimed_count + 1, QuestObjectiveDefinition.MAX_AMOUNT)
	_reward_claiming = false

func is_reward_claim_pending() -> bool:
	return _reward_claiming

## Resets the current run for a new acceptance. keep_history (extended rules)
## advances run_id and keeps the totals; legacy rules start over at run 1 so the
## state stays exactly what a v5 save can hold.
func begin_next_run(definition: QuestDefinition, keep_history: bool) -> bool:
	if keep_history and run_id >= QuestObjectiveDefinition.MAX_AMOUNT:
		return false
	var next_run := run_id + 1
	var completions := completion_count
	var claims := claimed_count
	initialize(definition)
	if keep_history:
		run_id = next_run
		completion_count = completions
		claimed_count = claims
	return true

func ever_completed() -> bool:
	return completion_count > 0

func ever_claimed() -> bool:
	return claimed_count > 0

## True when a v5 save record / v20 snapshot (current progress, completed,
## reward_claimed) holds everything this state knows. It is exactly the inverse
## of adopt_v5_flags(): anything more would be lost on save or replication.
func is_v5_representable() -> bool:
	return run_id == 1 \
		and completion_count == (1 if completed else 0) \
		and claimed_count == (1 if reward_claimed else 0) \
		and reported == completed

## Consistency of the history and current-run flags. A run can only follow a
## claimed run, so every earlier run was completed and claimed.
func invariant_errors(definition: QuestDefinition) -> PackedStringArray:
	var errors := PackedStringArray()
	if run_id < 1:
		errors.append("%s: run_id below 1" % quest_id)
	if claimed_count < 0 or claimed_count > completion_count or completion_count > run_id:
		errors.append("%s: history totals out of order (claimed %d, completed %d, run %d)" % [
			quest_id, claimed_count, completion_count, run_id])
	if reward_claimed and not (completed and reported):
		errors.append("%s: reward claimed before completion and report" % quest_id)
	if reported and not completed:
		errors.append("%s: reported before completion" % quest_id)
	if completed != objectives_met(definition):
		errors.append("%s: completed flag disagrees with objective progress" % quest_id)
	var earlier := run_id - 1
	if completion_count != earlier + (1 if completed else 0) or claimed_count != earlier + (1 if reward_claimed else 0):
		errors.append("%s: history totals disagree with run %d" % [quest_id, run_id])
	for objective in definition.objectives:
		if objective != null:
			var value := objective_progress(objective.objective_id)
			if value < 0 or value > objective.required_amount:
				errors.append("%s: progress of %s out of range" % [quest_id, objective.objective_id])
	return errors

## Installs a validated v6 record (QuestSaveCodec / protocol v21) into this
## object in place, so mirrors and listeners keep their reference. Progress for
## objectives this definition does not have is ignored.
func apply_record(record: Dictionary) -> void:
	var progress: Dictionary = record.get("progress_by_objective_id", {})
	for objective_id in _objective_ids:
		progress_by_objective_id[objective_id] = int(progress.get(String(objective_id), 0))
	run_id = int(record.run_id)
	completion_count = int(record.completion_count)
	claimed_count = int(record.claimed_count)
	completed = record.completed
	reported = record.reported
	reward_claimed = record.reward_claimed
	_reward_claiming = false

## Save v5 record. Callers check is_v5_representable() first.
func to_dict() -> Dictionary:
	return {"quest_id": String(quest_id), "progress": Array(progress), "completed": completed, "reward_claimed": reward_claimed}
