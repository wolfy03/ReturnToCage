class_name QuestInteractionContext
extends RefCounted
## An NPC conversation that the authority has already approved: the resident is
## real, in reach, and the actor is the validated, living player of this peer.
## Distance, life, ready-world and sender checks belong to the network and NPC
## adapters (STEP 5); quest domain code only checks that the approved resident
## and actor are the ones the quest asks for.

var npc_id: StringName
var actor_player_id: StringName

func _init(p_npc_id: StringName = &"", p_actor_player_id: StringName = &"") -> void:
	npc_id = p_npc_id
	actor_player_id = p_actor_player_id

func is_for(npc: StringName, actor: StringName) -> bool:
	return not npc.is_empty() and npc_id == npc and actor_player_id == actor
