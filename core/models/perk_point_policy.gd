class_name PerkPointPolicy
extends RefCounted
## Where perk points come from (P3), in one place: a starting point and one
## point per unlocked achievement of the list. Claiming an achievement's reward
## is not needed, and an unlock read from an older save counts the same. Points
## are derived from the unlock record each time, so a reward claim, a
## re-evaluation or a repeated event can never pay twice.

const STARTING_POINTS := 1
const ACHIEVEMENT_IDS: Array[StringName] = [&"first_collection", &"first_hunt", &"first_craft", &"first_quest", &"safe_return"]

static func total(achievements: AchievementState) -> int:
	var points := STARTING_POINTS
	if achievements == null:
		return points
	for achievement_id in ACHIEVEMENT_IDS:
		if achievements.is_unlocked(achievement_id):
			points += 1
	return points

## The most points any player can hold.
static func max_points() -> int:
	return STARTING_POINTS + ACHIEVEMENT_IDS.size()

static func validate(definitions: Array[ContentDefinition], ids: Array[StringName] = ACHIEVEMENT_IDS,
		starting_points: int = STARTING_POINTS) -> PackedStringArray:
	var errors := PackedStringArray()
	if starting_points < 0:
		errors.append("perk point policy: starting points must not be negative")
	var achievements: Dictionary[StringName, bool] = {}
	for definition in definitions:
		if definition is AchievementDefinition:
			achievements[definition.id] = true
	var seen: Dictionary[StringName, bool] = {}
	for achievement_id in ids:
		if seen.has(achievement_id):
			errors.append("perk point policy: duplicate achievement %s" % achievement_id)
		seen[achievement_id] = true
		if not achievements.has(achievement_id):
			errors.append("perk point policy: %s is not an AchievementDefinition" % achievement_id)
	return errors
