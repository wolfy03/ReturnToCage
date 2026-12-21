class_name PerkStateSnapshot
extends RefCounted
## The owner's perk state, sent by the host to that player only (protocol v24,
## P7):
##
##   {session_id, player_id, connection, revision, perk_revision,
##    total_points, available_points, ranks: [{perk_id, rank}]}
##
## revision grows with every send on the same connection; perk_revision is the
## owner's PerkState.revision, which purchase requests and the skill owner state
## (PlayerSkillStateSnapshot.perk_revision) refer to. Points come from the host:
## a client never adds points from its own, possibly late, achievement mirror.
## An empty rank list is a complete state too ("synchronized, nothing invested").

const KEYS := ["session_id", "player_id", "connection", "revision", "perk_revision", "total_points", "available_points", "ranks"]
const RANK_KEYS := ["perk_id", "rank"]
const MAX_REVISION := 0x7fffffff

var session_id: String = ""
var player_id: StringName = &""
var connection: int = 0
var revision: int = 0
var perk_revision: int = 0
var total_points: int = 0
var available_points: int = 0
var ranks: Dictionary[StringName, int] = {}
var error_message: String = ""

static func capture(p_session_id: String, p_player_id: StringName, p_connection: int, p_revision: int,
		personal: PersonalProgressionState, service: PerkService) -> PerkStateSnapshot:
	var snapshot := PerkStateSnapshot.new()
	snapshot.session_id = p_session_id
	snapshot.player_id = p_player_id
	snapshot.connection = p_connection
	snapshot.revision = p_revision
	if personal != null:
		snapshot.perk_revision = personal.perks.revision
		snapshot.ranks = personal.perks.ranks()
	var points := service.points(personal)
	snapshot.total_points = points.total
	snapshot.available_points = points.available
	return snapshot

func to_payload() -> Dictionary:
	var entries: Array[Dictionary] = []
	var ids: Array = ranks.keys()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for perk_id in ids:
		entries.append({"perk_id": String(perk_id), "rank": ranks[perk_id]})
	return {
		"session_id": session_id, "player_id": String(player_id), "connection": connection, "revision": revision,
		"perk_revision": perk_revision, "total_points": total_points, "available_points": available_points, "ranks": entries,
	}

static func from_payload(payload: Variant, registry: Node, expected_player_id: StringName) -> PerkStateSnapshot:
	var snapshot := PerkStateSnapshot.new()
	snapshot.error_message = _read(snapshot, payload, registry, expected_player_id)
	return snapshot

static func _read(snapshot: PerkStateSnapshot, payload: Variant, registry: Node, expected_player_id: StringName) -> String:
	if not payload is Dictionary:
		return "Perk state payload must be a Dictionary"
	var data := payload as Dictionary
	if data.size() != KEYS.size():
		return "Perk state has unexpected fields"
	for key in KEYS:
		if not data.has(key):
			return "Perk state is missing %s" % key
	for key in ["connection", "revision", "perk_revision", "total_points", "available_points"]:
		if not data[key] is int:
			return "Perk state %s must be an integer" % key
	if not data.session_id is String or not data.player_id is String or not data.ranks is Array:
		return "Perk state has a wrong type"
	if (data.session_id as String).is_empty() or (data.session_id as String).length() > PlayerSkillCommand.MAX_SESSION_LENGTH:
		return "Perk state session is malformed"
	if expected_player_id.is_empty() or data.player_id != String(expected_player_id):
		return "Perk state belongs to another player"
	if data.connection <= 0 or data.revision <= 0 or data.revision > MAX_REVISION or data.perk_revision < 0:
		return "Perk state context is out of range"
	if data.total_points < 0 or data.total_points > PerkPointPolicy.max_points():
		return "Perk state total is out of range"
	var read: Dictionary[StringName, int] = {}
	var spent := 0
	for raw in data.ranks:
		if not raw is Dictionary or (raw as Dictionary).size() != RANK_KEYS.size() or not raw.has("perk_id") or not raw.has("rank"):
			return "Perk state rank record is malformed"
		if not raw.perk_id is String or not raw.rank is int:
			return "Perk state rank record has a wrong type"
		var perk_id := StringName(raw.perk_id)
		var perk := registry.get_definition(perk_id) as PerkDefinition if registry != null else null
		if perk == null:
			return "Perk state names an unknown perk"
		if read.has(perk_id):
			return "Perk state rank is duplicated"
		if raw.rank < 1 or raw.rank > perk.max_rank:
			return "Perk state rank is out of range"
		read[perk_id] = raw.rank
		spent += perk.cost_up_to(raw.rank)
	for perk_id in read:
		for prerequisite in (registry.get_definition(perk_id) as PerkDefinition).prerequisites:
			if int(read.get(prerequisite.perk_id, 0)) < prerequisite.min_rank:
				return "Perk state misses a prerequisite"
	if spent > data.total_points or data.available_points != data.total_points - spent:
		return "Perk state points do not add up"
	snapshot.session_id = data.session_id
	snapshot.player_id = StringName(data.player_id)
	snapshot.connection = data.connection
	snapshot.revision = data.revision
	snapshot.perk_revision = data.perk_revision
	snapshot.total_points = data.total_points
	snapshot.available_points = data.available_points
	snapshot.ranks = read
	return ""
