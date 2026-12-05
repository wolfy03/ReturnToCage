class_name PersonalProgressionState
extends RefCounted

var player_id: StringName
var quest_states: Dictionary[StringName, QuestState] = {}
## Achievement record of this player. Null on the shipped path: nothing creates
## it until Save v6 can hold it (STEP 4/5). Exports refuse a non-empty one.
var achievements: AchievementState = null

func _init(p_player_id: StringName = &"") -> void:
	player_id = p_player_id
