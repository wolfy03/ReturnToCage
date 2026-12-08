class_name AchievementState
extends RefCounted
## One player's achievement record inside one save world, keyed by the
## persistent player_id (never peer_id, entity or actor IDs). Owned by that
## player's PersonalProgressionState. Memory model only in STEP 3: nothing
## creates it on the shipped path and Save v5 cannot hold it.
##
## stats    "<type>:<target>" -> total, plus the "<type>:*" all-targets bucket.
##          Both are raised by record_event() only, in the same call, so a
##          target total and its bucket can never disagree about an event.
## seen     fact keys of the same shape: "an approved event of this kind and
##          target happened at least once". Unlike stats it ignores the amount
##          and never grows; one-shot conditions read it.
## unlocked achievement_id -> Unlock. Permanent: later stat changes, removed
##          definitions or failed rewards never take one back.

enum RewardStatus { NONE, PENDING, CLAIMED }
## Why an unlock happened: a live event, or re-evaluating stored stats after a
## definition was added. Notification policy may treat them differently.
enum Cause { LIVE_EVENT, REEVALUATION }

class Unlock:
	extends RefCounted
	var unlocked_at_utc: int
	var reward_status: RewardStatus
	var cause: Cause
	func _init(p_at: int, p_status: RewardStatus, p_cause: Cause) -> void:
		unlocked_at_utc = p_at
		reward_status = p_status
		cause = p_cause

var player_id: StringName
var stats: Dictionary[StringName, int] = {}
var seen: Dictionary[StringName, bool] = {}
var unlocked: Dictionary[StringName, Unlock] = {}
## Raised once per committed change; never for a no-op (saturated stat, known
## fact, already unlocked). STEP 5 replicates by it.
var revision: int = 0
## The newest revision already announced to observers. Runtime only, like
## revision: it keeps a publisher from announcing an older revision after a
## synchronous observer (e.g. an unlock handler that claims) made a newer one.
var published_revision: int = 0
var _claiming: Dictionary[StringName, bool] = {}

func _init(p_player_id: StringName = &"") -> void:
	player_id = p_player_id

func is_empty() -> bool:
	return stats.is_empty() and seen.is_empty() and unlocked.is_empty()

func stat(key: StringName) -> int:
	return stats.get(key, 0)

func has_seen(key: StringName) -> bool:
	return seen.has(key)

## Adds one approved event: the target total and the all-targets bucket by
## amount (saturating at MAX_AMOUNT), and both fact keys. Returns true if any
## stored value changed.
func record_event(type: int, target_id: StringName, amount: int) -> bool:
	if amount <= 0 or target_id.is_empty():
		return false
	var changed := false
	for key in [AchievementConditionDefinition.make_key(type, target_id), AchievementConditionDefinition.make_key(type, &"")]:
		var current := stat(key)
		var room := QuestObjectiveDefinition.MAX_AMOUNT - current
		if room > 0:
			stats[key] = current + mini(amount, room)
			changed = true
		if not seen.has(key):
			seen[key] = true
			changed = true
	if changed:
		revision += 1
	return changed

func is_unlocked(achievement_id: StringName) -> bool:
	return unlocked.has(achievement_id)

func unlock_record(achievement_id: StringName) -> Unlock:
	return unlocked.get(achievement_id)

## Records the first unlock. A second call for the same achievement changes nothing.
func unlock(achievement_id: StringName, at_utc: int, has_reward: bool, cause: Cause) -> bool:
	if unlocked.has(achievement_id):
		return false
	unlocked[achievement_id] = Unlock.new(at_utc, RewardStatus.PENDING if has_reward else RewardStatus.NONE, cause)
	revision += 1
	return true

func begin_reward_claim(achievement_id: StringName) -> bool:
	var record := unlock_record(achievement_id)
	if record == null or record.reward_status != RewardStatus.PENDING or _claiming.has(achievement_id):
		return false
	_claiming[achievement_id] = true
	return true

## Marks the reward paid. Called inside the inventory batch, before observers run.
func commit_reward_claim(achievement_id: StringName) -> void:
	var record := unlock_record(achievement_id)
	if record != null and record.reward_status == RewardStatus.PENDING:
		record.reward_status = RewardStatus.CLAIMED
		revision += 1

func end_reward_claim(achievement_id: StringName) -> void:
	_claiming.erase(achievement_id)

## Client mirror: replaces the recorded values with source's (null = empty)
## and adopts the host's revision, keeping this object.
func mirror_values(source: AchievementState, p_revision: int) -> void:
	stats.clear()
	seen.clear()
	unlocked.clear()
	if source != null:
		stats.merge(source.stats)
		seen.merge(source.seen)
		unlocked.merge(source.unlocked)
	revision = p_revision
	published_revision = p_revision
