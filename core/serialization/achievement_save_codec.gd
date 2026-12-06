class_name AchievementSaveCodec
extends RefCounted
## Save v6 form of one player's AchievementState
## (players[id].personal_progression.achievements). The owner is the parent
## player record.
##
##   stats:    [{event_type, target_id, all_targets, value}]
##   seen:     [{event_type, target_id, all_targets}]
##   unlocked: [{achievement_id, unlocked_at_utc, reward_status, cause}]
##
## A statistic key is written as its parts, not as the runtime string:
## event_type is the QuestObjectiveDefinition.ObjectiveType value, and the
## all-targets bucket ("<type>:*" at runtime) is all_targets = true with an
## empty target_id. Arrays are sorted by key / achievement id, so the same state
## always writes the same file. reward_status (NONE/PENDING/CLAIMED) and cause
## (LIVE_EVENT/REEVALUATION) are written by name. Runtime-only values (revision,
## the published revision, the claim lock) are not saved.
##
## Unlocks of achievements whose definition no longer exists are kept: an
## unlock and a paid reward are permanent history.

const STAT_KEYS: Array[String] = ["event_type", "target_id", "all_targets", "value"]
const SEEN_KEYS: Array[String] = ["event_type", "target_id", "all_targets"]
const UNLOCK_KEYS: Array[String] = ["achievement_id", "unlocked_at_utc", "reward_status", "cause"]
const SECTION_KEYS: Array[String] = ["stats", "seen", "unlocked"]

static func empty() -> Dictionary:
	return {"stats": [], "seen": [], "unlocked": []}

static func to_v6(state: AchievementState) -> Dictionary:
	if state == null:
		return empty()
	var stats: Array[Dictionary] = []
	for key in _sorted(state.stats.keys()):
		var entry := _key_parts(key)
		entry["value"] = state.stats[key]
		stats.append(entry)
	var seen: Array[Dictionary] = []
	for key in _sorted(state.seen.keys()):
		seen.append(_key_parts(key))
	var unlocked: Array[Dictionary] = []
	for achievement_id in _sorted(state.unlocked.keys()):
		var record: AchievementState.Unlock = state.unlocked[achievement_id]
		unlocked.append({
			"achievement_id": String(achievement_id),
			"unlocked_at_utc": record.unlocked_at_utc,
			"reward_status": AchievementState.RewardStatus.keys()[record.reward_status],
			"cause": AchievementState.Cause.keys()[record.cause],
		})
	return {"stats": stats, "seen": seen, "unlocked": unlocked}

## Reads the section strictly. Returns [state_or_null, error]; an all-empty
## section yields null so a player without achievements keeps no record.
static func read_v6(raw: Variant, player_id: StringName) -> Array:
	var label := String(player_id)
	if not raw is Dictionary:
		return [null, "Invalid Save v6 achievement record: %s" % label]
	var data: Dictionary = raw
	for key in data:
		if not key is String or not SECTION_KEYS.has(key):
			return [null, "Unknown field in Save v6 achievement record: %s" % label]
	for key in SECTION_KEYS:
		if not data.get(key, null) is Array:
			return [null, "Invalid Save v6 achievement %s: %s" % [key, label]]
	var state := AchievementState.new(player_id)
	for raw_stat in data.stats:
		var parsed := _parse_key(raw_stat, STAT_KEYS)
		if parsed.is_empty():
			return [null, "Invalid Save v6 achievement statistic: %s" % label]
		var key: StringName = parsed.key
		var value: Variant = raw_stat.value
		if not SaveData.is_integer(value) or int(value) < 1 or int(value) > QuestObjectiveDefinition.MAX_AMOUNT:
			return [null, "Invalid Save v6 achievement statistic value: %s/%s" % [label, key]]
		if state.stats.has(key):
			return [null, "Duplicate Save v6 achievement statistic: %s/%s" % [label, key]]
		state.stats[key] = int(value)
	for raw_seen in data.seen:
		var parsed := _parse_key(raw_seen, SEEN_KEYS)
		if parsed.is_empty():
			return [null, "Invalid Save v6 achievement fact: %s" % label]
		if state.seen.has(parsed.key):
			return [null, "Duplicate Save v6 achievement fact: %s/%s" % [label, parsed.key]]
		state.seen[parsed.key] = true
	for raw_unlock in data.unlocked:
		var error := _unlock_error(raw_unlock)
		if not error.is_empty():
			return [null, "%s: %s" % [error, label]]
		var achievement_id := StringName(raw_unlock.achievement_id)
		if state.unlocked.has(achievement_id):
			return [null, "Duplicate Save v6 achievement unlock: %s/%s" % [label, achievement_id]]
		var status := AchievementState.RewardStatus.get(raw_unlock.reward_status) as AchievementState.RewardStatus
		var cause := AchievementState.Cause.get(raw_unlock.cause) as AchievementState.Cause
		state.unlocked[achievement_id] = AchievementState.Unlock.new(int(raw_unlock.unlocked_at_utc), status, cause)
	var consistency := _consistency_error(state)
	if not consistency.is_empty():
		return [null, "%s: %s" % [consistency, label]]
	return [null if state.is_empty() else state, ""]

## record_event() raises a target total and its bucket together and remembers
## both facts, so a stored target implies its fact, its bucket and a bucket at
## least as large; a fact for a target implies the bucket fact.
static func _consistency_error(state: AchievementState) -> String:
	for key in state.stats:
		if not state.seen.has(key):
			return "Save v6 achievement statistic without its fact"
		var bucket := _bucket_of(key)
		if bucket != key and state.stat(bucket) < state.stats[key]:
			return "Save v6 achievement bucket below its target statistic"
	for key in state.seen:
		if not state.seen.has(_bucket_of(key)):
			return "Save v6 achievement fact without its bucket fact"
	return ""

static func _bucket_of(key: StringName) -> StringName:
	var text := String(key)
	return StringName(text.substr(0, text.find(":")) + ":*")

static func _key_parts(key: StringName) -> Dictionary:
	var text := String(key)
	var split := text.find(":")
	var target := text.substr(split + 1)
	var all_targets := target == "*"
	return {"event_type": int(text.substr(0, split)), "target_id": "" if all_targets else target, "all_targets": all_targets}

static func _parse_key(raw: Variant, keys: Array[String]) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var entry: Dictionary = raw
	if entry.size() != keys.size():
		return {}
	for key in keys:
		if not entry.has(key):
			return {}
	var type: Variant = entry.event_type
	if not SaveData.is_integer(type) or int(type) < 0 or int(type) >= QuestObjectiveDefinition.ObjectiveType.size():
		return {}
	if not entry.all_targets is bool or not entry.target_id is String:
		return {}
	var target: String = entry.target_id
	if entry.all_targets != target.is_empty() or target == "*" or target.contains(":"):
		return {}
	return {"key": AchievementConditionDefinition.make_key(int(type), StringName(target))}

static func _unlock_error(raw: Variant) -> String:
	if not raw is Dictionary or raw.size() != UNLOCK_KEYS.size():
		return "Invalid Save v6 achievement unlock"
	for key in UNLOCK_KEYS:
		if not raw.has(key):
			return "Invalid Save v6 achievement unlock"
	if not raw.achievement_id is String or String(raw.achievement_id).is_empty():
		return "Invalid Save v6 achievement id"
	if not SaveData.is_integer(raw.unlocked_at_utc) or int(raw.unlocked_at_utc) < 0:
		return "Invalid Save v6 achievement unlock time"
	if not raw.reward_status is String or not AchievementState.RewardStatus.has(raw.reward_status):
		return "Invalid Save v6 achievement reward status"
	if not raw.cause is String or not AchievementState.Cause.has(raw.cause):
		return "Invalid Save v6 achievement unlock cause"
	return ""

static func _sorted(keys: Array) -> Array:
	var result := keys.duplicate()
	result.sort_custom(func(left: StringName, right: StringName) -> bool: return String(left) < String(right))
	return result
