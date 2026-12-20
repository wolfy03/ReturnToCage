class_name SkillState
extends RefCounted

## Per-player active skill cooldowns (S2). Runtime state only: the static
## length lives in SkillDefinition.cooldown_seconds and is never written back.
##
## PlayerState owns one instance per persistent player_id, so the remaining time
## survives actor replacement, world transitions and detach/reattach. Time moves
## only through tick(), which GameSession._process() calls under the same gate
## as the player's effects. Nothing here knows about peers, actors or the clock.
##
## Contract (asserted by tests/unit/test_skill_state.gd):
## - start() on a skill that is still cooling down is rejected. It neither
##   extends nor shortens the cooldown and emits nothing; a skill can only start
##   again after its cooldown_finished.
## - Each accepted start() emits cooldown_started once. Each cooldown emits
##   cooldown_finished once, from the tick that reaches 0, however large that
##   delta is. The entry is removed before the signal is emitted.
## - Negative, zero, NaN and infinite input never adds or corrupts time.
## - reset() clears every entry without emitting cooldown_finished: clearing a
##   session is not an expiry.
## - A false mutation guard (non-authoritative mirror) rejects start() and
##   tick(), so a client mirror can neither expire a cooldown nor announce it.

signal cooldown_started(skill_id: StringName, seconds: float)
signal cooldown_finished(skill_id: StringName)

var _remaining: Dictionary[StringName, float] = {}
var _mutation_guard: Callable

func _init(mutation_guard: Callable = Callable()) -> void:
	_mutation_guard = mutation_guard

## Remaining cooldown seconds, 0.0 when the skill is ready.
func remaining(skill_id: StringName) -> float:
	return _remaining.get(skill_id, 0.0)

func is_cooling_down(skill_id: StringName) -> bool:
	return _remaining.has(skill_id)

## Skill IDs currently cooling down, in ascending ID order.
func active_skill_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	ids.assign(_remaining.keys())
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return ids

func start(skill_id: StringName, seconds: float) -> bool:
	if skill_id.is_empty() or not is_finite(seconds) or seconds <= 0.0:
		return false
	if _remaining.has(skill_id) or not _can_mutate():
		return false
	_remaining[skill_id] = seconds
	cooldown_started.emit(skill_id, seconds)
	return true

func tick(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0 or _remaining.is_empty() or not _can_mutate():
		return
	var expired: Array[StringName] = []
	for skill_id in active_skill_ids():
		var next: float = _remaining[skill_id] - delta
		if next <= 0.0:
			_remaining.erase(skill_id)
			expired.append(skill_id)
		else:
			_remaining[skill_id] = next
	# Every entry is settled before any listener runs. A listener that starts a
	# later-expired skill again supersedes that skill's expiry notice, so no
	# observer ever sees "finished" while the skill is cooling down.
	for skill_id in expired:
		if not _remaining.has(skill_id):
			cooldown_finished.emit(skill_id)

func reset() -> void:
	_remaining.clear()

## Replace every entry with validated saved values (S3). A lifecycle swap like
## reset(): no signal is emitted. Returns false and keeps the current entries if
## any ID is empty or any value is not a finite positive number.
func restore(values: Dictionary[StringName, float]) -> bool:
	for skill_id in values:
		var seconds: float = values[skill_id]
		if skill_id.is_empty() or not is_finite(seconds) or seconds <= 0.0:
			return false
	_remaining = values.duplicate()
	return true

func _can_mutate() -> bool:
	return not _mutation_guard.is_valid() or bool(_mutation_guard.call())
