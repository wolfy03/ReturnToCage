class_name AchievementStateSnapshot
extends RefCounted
## Protocol v21 owner-private achievement snapshot: one player's statistics,
## facts and unlocks in the Save v6 shape (AchievementSaveCodec.to_v6), with the
## owner's achievement revision. The host sends it only to that owner's peer;
## no shared, roster or handshake payload carries achievement data. The
## receiver validates it with the strict v6 reader and only mirrors values.

var owner_player_id: StringName = &""
var revision: int = 0
## Validated v6 achievement section; all lists empty for a player without one.
var record: Dictionary = AchievementSaveCodec.empty()
var error_message: String = ""

func to_payload() -> Dictionary:
	return {"owner_player_id": String(owner_player_id), "revision": revision, "record": record.duplicate(true)}

static func from_state(owner: StringName, state: AchievementState) -> AchievementStateSnapshot:
	var result := AchievementStateSnapshot.new()
	result.owner_player_id = owner
	result.revision = state.revision if state != null else 0
	result.record = AchievementSaveCodec.to_v6(state)
	return result

static func from_payload(payload: Dictionary, expected_owner: StringName) -> AchievementStateSnapshot:
	var result := AchievementStateSnapshot.new()
	if payload.size() != 3 or not (payload.get("owner_player_id", null) is String or payload.get("owner_player_id", null) is StringName) \
			or not payload.get("revision", null) is int or not payload.get("record", null) is Dictionary:
		result.error_message = "Invalid achievement snapshot fields"
		return result
	result.owner_player_id = StringName(payload["owner_player_id"])
	result.revision = payload["revision"]
	if result.owner_player_id.is_empty() or result.owner_player_id != expected_owner or result.revision < 0:
		result.error_message = "Invalid achievement snapshot owner"
		return result
	var read := AchievementSaveCodec.read_v6(payload["record"], result.owner_player_id)
	if not String(read[1]).is_empty():
		result.error_message = "Invalid achievement snapshot record: %s" % read[1]
		return result
	result.record = AchievementSaveCodec.to_v6(read[0])
	return result

## The validated record as a detached AchievementState (null when empty).
func to_state() -> AchievementState:
	return AchievementSaveCodec.read_v6(record, owner_player_id)[0]
