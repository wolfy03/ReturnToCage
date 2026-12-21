class_name PersonalProgressionState
extends RefCounted

var player_id: StringName
var quest_states: Dictionary[StringName, QuestState] = {}
## Achievement record of this player. Null until something records one; the
## shipped session does not record achievements yet (STEP 5). Save v6 holds it;
## v5 exports refuse a non-empty one.
var achievements: AchievementState = null
## Save v6 archive entries of this player's quests that the current content
## cannot activate (QuestSaveCodec). Kept and written back unchanged; never
## played, replicated or paid.
var archived_quests: Array[Dictionary] = []
## Invested perk ranks (P3). Points are derived from achievements, never stored.
var perks: PerkState = PerkState.new()

func _init(p_player_id: StringName = &"") -> void:
	player_id = p_player_id
