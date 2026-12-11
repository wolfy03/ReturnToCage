class_name QuestBaselineBatch
extends RefCounted
## Detached staging for the reliable v21 ready baseline. Only END can commit
## the shared/owned quest records and the owner's (possibly empty) achievement.

var batch := 0
var generation := -1
var complete := false
var ended := false
var failure := ""
var quest_count: int:
	get: return keys.size()
var keys: Dictionary = {}
var quests: Array[QuestStateSnapshot] = []
var achievement: AchievementStateSnapshot

func begin(p_batch: int, session_matches: bool, p_generation: int) -> bool:
	if not session_matches or p_batch <= 0:
		return false
	if p_generation < generation or (p_generation == generation and p_batch <= batch):
		return false
	generation = p_generation
	batch = p_batch
	complete = false
	ended = false
	failure = ""
	keys.clear()
	clear_staged_records()
	return true

func accepts(p_batch: int) -> bool:
	return p_batch == batch and batch > 0 and not ended

func record_quest(p_batch: int, owner_player_id: StringName, quest_id: StringName) -> bool:
	if not accepts(p_batch):
		return false
	var key := "%s/%s" % [owner_player_id, quest_id]
	if keys.has(key):
		fail("Duplicate quest baseline record")
		return false
	keys[key] = true
	return true

func record_achievement(p_batch: int, snapshot: AchievementStateSnapshot) -> bool:
	if not accepts(p_batch):
		return false
	if snapshot == null or not snapshot.error_message.is_empty() or achievement != null:
		fail("Invalid or duplicate achievement baseline record")
		return false
	achievement = snapshot
	return true

func finish(p_batch: int, expected_quests: int) -> bool:
	if not accepts(p_batch):
		return false
	if expected_quests != quest_count or achievement == null:
		fail("Quest baseline is missing required records")
		return false
	ended = true
	complete = true
	return true

func fail(reason: String) -> void:
	ended = true
	complete = false
	failure = reason
	keys.clear()
	clear_staged_records()

func clear_staged_records() -> void:
	quests.clear()
	achievement = null
