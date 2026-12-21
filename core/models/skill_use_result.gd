class_name SkillUseResult
extends RefCounted
## Outcome of one skill activation request (S4). Typed codes only: UI text and
## network replies are built from the code by their own layers.

enum Code {
	OK,
	## No skill is assigned to the slot (or the slot is out of range).
	INVALID_SLOT,
	## The skill, its effect or its cost is unusable content.
	INVALID_CONTENT,
	## The caller does not simulate this actor.
	NO_AUTHORITY,
	## The actor is not the player's current, attached actor in its world.
	INVALID_ACTOR,
	## The session is not running a settlement or an expedition.
	INVALID_SESSION,
	## Dead, respawning or a retired life.
	NOT_ALIVE,
	## Not idle: attacking, hurt, dodging, climbing, returning, a buffered
	## combat input, or another activation still being committed.
	BUSY,
	## The player has no right to use this skill.
	LOCKED,
	## The skill is still cooling down.
	COOLDOWN,
	## Not enough stamina for the final cost.
	NO_STAMINA,
	NO_MANA,
	HEALTH_FULL,
}

var success: bool = false
var code: Code = Code.INVALID_SLOT
var slot: int = 0
var skill_id: StringName = &""
## The final cost: paid when success is true, otherwise what would have been
## charged (0 when the skill could not be resolved).
var stamina_cost: float = 0.0
var mana_cost: float = 0.0

static func make(p_code: Code, p_slot: int, p_skill_id: StringName = &"", p_cost: float = 0.0) -> SkillUseResult:
	var result := SkillUseResult.new()
	result.success = p_code == Code.OK
	result.code = p_code
	result.slot = p_slot
	result.skill_id = p_skill_id
	result.stamina_cost = p_cost
	var skill := ContentRegistry.get_skill_by_slot(p_slot)
	if skill != null and skill.id == p_skill_id:
		result.mana_cost = skill.mana_cost
	return result

func code_name() -> StringName:
	return StringName(Code.keys()[code])
