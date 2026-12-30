class_name CombatSystem
extends Node3D
## Everything about fighting in one place: the foes, shots in the air, and who
## hit whom. Decisions are made only where [member deciding] is true, on the
## host or in a single-player world; a guest just shows the news.

signal foe_hit(index: int, amount: float, at: Vector3, fell: bool)
signal hero_hit(slot: int, amount: float, push: Vector3, slow: float)
signal hero_fell(slot: int)
signal hero_woke(slot: int, at: Vector3)
signal threw(kind: StringName, from: Vector3, velocity: Vector3)
signal looted(kind: StringName)

const REST_BEFORE_HEALING := 8.0
const HEALING := 2.0
var world: GameWorld
var deciding := true
var foes: Array[EnemyBody] = []
var _calm: Dictionary[int, float] = {}

func setup(p_world: GameWorld) -> void:
	world = p_world
	deciding = world.deciding
	name = "Wilds"

func _ready() -> void:
	for id in world.layout.foes:
		var foe := EnemyBody.new()
		foe.setup(id, foes.size(), world.layout.foes[id])
		foe.wilds = self
		foe.thinking = deciding
		foes.append(foe)
		add_child(foe)

func add_hero(hero: PlayerBody) -> void:
	hero.assist = _meant_foe
	if deciding:
		hero.swinging.connect(_swing.bind(hero))

# ------------------------------------------------------------------ queries

func standing_heroes() -> Array[PlayerBody]:
	var list: Array[PlayerBody] = []
	for hero: PlayerBody in world.heroes.values():
		if hero.fight.action != CombatState.Action.FAINT:
			list.append(hero)
	return list

func nearest_hero(at: Vector3) -> PlayerBody:
	var best: PlayerBody = null
	for hero in standing_heroes():
		if best == null or at.distance_squared_to(hero.global_position) < at.distance_squared_to(best.global_position):
			best = hero
	return best

func neighbours(foe: EnemyBody) -> Array[EnemyBody]:
	return foes.filter(func(other: EnemyBody) -> bool: return other != foe and other.is_alive() and other.global_position.distance_squared_to(foe.global_position) < 2.5)

## The foe a swing or a throw is meant for: close ahead of the paws, or close to
## the middle of the screen. Null leaves the hero's own aim alone.
func _meant_foe(hero: PlayerBody) -> Variant:
	var far: bool = hero.fight.rule().has("shot")
	var best: Variant = null
	var score := deg_to_rad(9.0) if far else 4.2
	for foe in foes:
		if not foe.is_alive():
			continue
		var gap := foe.middle() - hero.chest()
		if far:
			var off := hero.aim.angle_to(gap)
			if gap.length() < 26.0 and off < score:
				score = off
				# Aim ahead of the drop and of the foe's own steps.
				var flight: float = gap.length() / hero.fight.rule().shot
				best = foe.middle() + foe.velocity * flight + Vector3.UP * 3.0 * flight * flight
		else:
			var flat := Vector3(gap.x, 0, gap.z)
			if flat.length() < score and absf(gap.y) < 2.2 and hero.facing().angle_to(flat) < deg_to_rad(80):
				score = flat.length()
				best = foe.middle()
	return best

# ---------------------------------------------------------------- decisions

func _swing(hero: PlayerBody) -> void:
	var rule := hero.fight.rule()
	if rule.has("shot"):
		if not hero.fight.loosed:
			hero.fight.loosed = true
			var shot := throw(&"pebble", hero.chest() + hero.aim * 0.5 + Vector3.UP * 0.15, hero.aim * float(rule.shot))
			shot.owner_slot = hero.slot
			shot.damage = rule.damage
			shot.push = rule.push
		return
	for foe in foes:
		if not foe.is_alive() or hero.fight.struck.has(foe.index):
			continue
		var gap := foe.middle() - hero.chest()
		var flat := Vector3(gap.x, 0, gap.z)
		if flat.length() < rule.reach + foe.rule.size and absf(gap.y) < 1.9 and (flat.length() < 0.7 or hero.facing().angle_to(flat) < deg_to_rad(rule.arc * 0.5)):
			hero.fight.struck[foe.index] = true
			hurt_foe(foe, rule.damage, flat.normalized() * float(rule.push) + Vector3.UP * 2.0, hero)

func hurt_foe(foe: EnemyBody, amount: float, push: Vector3, by: PlayerBody) -> void:
	if not deciding or not foe.is_alive():
		return
	var fell := foe.suffer(amount, push, by)
	foe_hit.emit(foe.index, amount, foe.middle(), fell)
	if fell:
		world.state.defeat(foe.kind)
		looted.emit(foe.kind)

## False when the hero dodged it or still blinks from the last blow.
func hurt_hero(hero: PlayerBody, amount: float, push: Vector3, slow: float = 0.0) -> bool:
	if not deciding or hero.fight.is_safe():
		return false
	hero.fight.health = maxf(0.0, hero.fight.health - amount)
	_calm[hero.slot] = 0.0
	hero.suffer(push, slow)
	hero_hit.emit(hero.slot, amount, push, slow)
	if hero.fight.health <= 0.0:
		hero.fight.faint()
		hero_fell.emit(hero.slot)
	return true

func throw(kind: StringName, from: Vector3, velocity: Vector3, by: EnemyBody = null) -> Projectile:
	var shot := show_shot(kind, from, velocity)
	if by != null:
		shot.damage = by.damage
	shot.judge = _judge
	threw.emit(kind, from, velocity)
	return shot

func show_shot(kind: StringName, from: Vector3, velocity: Vector3) -> Projectile:
	var shot := Projectile.create(kind, from, velocity, world.visuals)
	add_child(shot)
	return shot

func _judge(shot: Projectile, from: Vector3, to: Vector3) -> bool:
	if shot.owner_slot >= 0:
		for foe in foes:
			if foe.is_alive() and Geometry3D.get_closest_point_to_segment(foe.middle(), from, to).distance_to(foe.middle()) < foe.rule.size + 0.15:
				hurt_foe(foe, shot.damage, shot.velocity.normalized() * shot.push + Vector3.UP, world.heroes.get(shot.owner_slot))
				return true
		return false
	for hero in standing_heroes():
		if Geometry3D.get_closest_point_to_segment(hero.chest(), from, to).distance_to(hero.chest()) < 0.6:
			hurt_hero(hero, shot.damage, shot.velocity.normalized() * 2.0, GameRules.WEB_SECONDS)
			return true          # a rolled-through web is torn all the same
	return false

func _physics_process(delta: float) -> void:
	if not deciding:
		return
	for hero: PlayerBody in world.heroes.values():
		_calm[hero.slot] = _calm.get(hero.slot, 0.0) + delta
		if hero.fight.action == CombatState.Action.FAINT:
			if hero.fight.elapsed >= CombatState.FAINT_SECONDS:
				var at := world.state.wake_place(hero.global_position)
				hero.wake(at)
				hero_woke.emit(hero.slot, at)
		elif _calm[hero.slot] > REST_BEFORE_HEALING:
			hero.fight.health = minf(GameRules.HEALTH, hero.fight.health + HEALING * delta)

func eat(hero: PlayerBody) -> CommandResult:
	if hero.fight.health >= GameRules.HEALTH or hero.fight.action == CombatState.Action.FAINT:
		return CommandResult.make(false, &"game_not_hungry")
	var result := world.state.eat()
	if result.success:
		hero.fight.health = minf(GameRules.HEALTH, hero.fight.health + GameRules.MEAL)
	return result
