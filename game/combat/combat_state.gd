class_name CombatState
extends RefCounted
## What a hero does with its paws, beside [enum PlayerBody.Mode]: attacks, rolls,
## hit-stun and fainting. Runs on the hero's physics steps and never touches the
## scene. One early press is remembered for a moment; the newest press wins.

enum Action { IDLE, STARTUP, ACTIVE, RECOVERY, ROLL, HURT, FAINT }
const MEMORY := 0.25
const HURT_SECONDS := 0.25
const GUARD_SECONDS := 0.8       ## no second hit right after one
const FAINT_SECONDS := 3.0

var action := Action.IDLE
var weapon: StringName = &"sword"
var step := 0
var elapsed := 0.0
var serial := 0                  ## grows with every new action, for the picture
var health := GameRules.HEALTH
var guard := 0.0
var slow := 0.0                  ## seconds left in a web
var struck := {}                 ## foes this swing already hit
var loosed := false              ## this step already threw its shot
var _wish: StringName = &""
var _wish_left := 0.0

func rule() -> Dictionary:
	return GameRules.WEAPONS[weapon][step]

func seconds() -> float:
	match action:
		Action.ROLL: return GameRules.ROLL.seconds
		Action.HURT: return HURT_SECONDS
		Action.FAINT: return FAINT_SECONDS
		Action.IDLE: return 0.0
	var r := rule()
	return r.startup + r.active + r.recovery

func is_attacking() -> bool:
	return action in [Action.STARTUP, Action.ACTIVE, Action.RECOVERY]

func is_free() -> bool:
	return action == Action.IDLE or action == Action.RECOVERY

func is_safe() -> bool:
	return action == Action.FAINT or guard > 0.0 or action == Action.ROLL and elapsed < GameRules.ROLL.safe

func _begin(next: Action) -> void:
	action = next
	elapsed = 0.0
	serial += 1

func tick(delta: float) -> void:
	guard = maxf(0.0, guard - delta)
	slow = maxf(0.0, slow - delta)
	_wish_left -= delta
	if _wish_left <= 0.0:
		_wish = &""
	if action == Action.IDLE:
		return
	elapsed += delta
	if is_attacking():
		var r := rule()
		if elapsed < r.startup:
			return
		# A long tick still passes through ACTIVE once.
		if action == Action.STARTUP or elapsed < r.startup + r.active:
			action = Action.ACTIVE
			return
		action = Action.RECOVERY
	if elapsed >= seconds() and action != Action.FAINT:
		action = Action.IDLE

func remember(wish: StringName) -> void:
	_wish = wish
	_wish_left = MEMORY

## The remembered press when it can start now. It is spent either way.
func take(grounded: bool, stamina: float) -> StringName:
	if _wish.is_empty() or not is_free():
		return &""
	if _wish == &"attack" and action == Action.RECOVERY:
		if step + 1 >= GameRules.WEAPONS[weapon].size() or elapsed < rule().chain:
			return &""
	var wish := _wish
	_wish = &""
	if wish == &"roll":
		return wish if grounded and stamina >= GameRules.ROLL.cost else &""
	return wish if stamina >= GameRules.WEAPONS[weapon][_next_step()].cost else &""

func _next_step() -> int:
	return step + 1 if action == Action.RECOVERY else 0

func attack() -> void:
	step = _next_step()
	struck = {}
	loosed = false
	_begin(Action.STARTUP)

func roll() -> void:
	step = 0
	_begin(Action.ROLL)

func hurt() -> void:
	_wish = &""
	step = 0
	guard = GUARD_SECONDS
	_begin(Action.HURT)

func faint() -> void:
	_wish = &""
	step = 0
	health = 0.0
	slow = 0.0
	_begin(Action.FAINT)

func wake() -> void:
	health = GameRules.HEALTH
	guard = 2.0
	_begin(Action.IDLE)

func draw_weapon(id: StringName) -> void:
	if action == Action.IDLE:
		weapon = id
		step = 0
