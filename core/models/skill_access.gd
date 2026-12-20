class_name SkillAccess
extends RefCounted
## Whether a player may use a skill and what it costs them (S4).
##
## GameSession.resolve_skill_access() builds one per query and never changes
## any state to do it. Today the answer is the definition's granted_by_default
## and stamina_cost; constellation perks (P5) will adjust the same object, so
## the HUD, the activation check and the perk UI all read one answer.

var player_id: StringName
var skill_id: StringName
## False when the ID names no SkillDefinition or no player was given.
var valid: bool = false
var granted: bool = false
## Final stamina cost after every adjustment.
var stamina_cost: float = 0.0
