class_name QuestBaselineBatch
extends RefCounted
## Client-side bookkeeping of one protocol v21 ready baseline (STEP 5-3).
##
## The host sends begin(batch, session), the records, end(batch, quest count).
## This model only decides which messages belong to the batch being received;
## it never touches session state. A batch completes only when its end matches
## the records accepted for it, so an empty baseline (zero quests) is complete
## while a batch that never ended is not. A begin for another session is
## ignored; on the same transport generation a batch number at or below the
## latest begun one is late and ignored; a new transport generation starts over
## whatever its number.

var batch := 0
var generation := -1
var complete := false
## Unique validated quest records accepted for this batch.
var quest_count := 0
## "owner/quest" keys ("/quest" for shared) the batch contained.
var keys: Dictionary = {}

## Returns true when this begin starts a new batch.
func begin(p_batch: int, session_matches: bool, p_generation: int) -> bool:
	if not session_matches or p_batch <= 0:
		return false
	if p_generation == generation and p_batch <= batch:
		return false
	generation = p_generation
	batch = p_batch
	keys.clear()
	quest_count = 0
	complete = false
	return true

## True while a record for p_batch belongs to the batch being received.
func accepts(p_batch: int) -> bool:
	return p_batch == batch and batch > 0 and not complete

## Records one validated quest record of p_batch. Only a key not seen in this
## batch counts (STEP 5.1): a repeated (owner, quest) record returns false, is
## not applied by the caller and never stands in for a missing record, so a
## batch of one unique record sent twice cannot finish as two.
func record_quest(p_batch: int, owner_player_id: StringName, quest_id: StringName) -> bool:
	var key := "%s/%s" % [owner_player_id, quest_id]
	if not accepts(p_batch) or keys.has(key):
		return false
	quest_count += 1
	keys[key] = true
	return true

## Returns true when p_batch ends here with the expected number of unique
## records. Otherwise the batch stays incomplete: the caller neither prunes
## mirrors nor reports the baseline as complete, and the next begin replaces it.
func finish(p_batch: int, expected_quests: int) -> bool:
	if not accepts(p_batch) or expected_quests != quest_count:
		return false
	complete = true
	return true
