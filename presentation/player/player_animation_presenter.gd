class_name PlayerAnimationPresenter
extends Node2D

const Overhead := preload("res://presentation/overhead_effect.gd")
## Read-only adapter from PlayerActor gameplay/network presentation signals to
## visual state. It never changes combat, movement, damage, stamina or physics.

enum Transient { NONE, ATTACK, DODGE, HURT }

const RUN_VELOCITY_THRESHOLD := 5.0
const PRESENTATION_EPSILON := 0.0001
const HURT_BLINK_COUNT := 3
const HURT_FLASH := Color(1.8, 1.8, 1.8)
const HURT_DIM := Color(1.0, 1.0, 1.0, 0.28)

@export var profile: CharacterAnimationProfile
@onready var sprite: AnimatedSprite2D = %Sprite
@onready var twig: TwigSprite = %Twig
@onready var spear: SpearSprite = %Spear
@onready var bow: BowSprite = %Bow
@onready var placeholder: Node2D = %PlaceholderVisual

var actor: PlayerActor
var _current_animation: StringName
var _current_frame: int = 0
var _remote_transient: Transient = Transient.NONE
var _remote_elapsed: float = 0.0
var _remote_duration: float = 0.0
var _hurt_blink_elapsed := -1.0
var _pre_hit_modulate := Color.WHITE
var _preview_angle := 0.0
var _preview_active := false
var _attack_key: StringName
var _attack_combo_step: int = 0
var _attack_facing: float = 1.0
var _attack_startup: float = 0.0
var _attack_active: float = 0.0
var _attack_recovery: float = 0.0
var _dodge_direction: float = 1.0
var _restart_requested: bool = false
var _was_airborne := false
var _land_remaining := 0.0
var _save_sleep_requested := false
## Magnitude only. Facing sets the sign of x around it, so an authored visual
## scale and a left-facing actor compose instead of overwriting each other.
var _base_scale: Vector2 = Vector2.ONE
var _warned_missing: Dictionary[StringName, bool] = {}

func _ready() -> void:
	sprite.frame_changed.connect(_refresh_weapon)

func _refresh_weapon() -> void:
	if actor == null or bow == null:
		return
	var weapon_id := actor.network.displayed_weapon_id
	# The twig's third strike and both spears share the lunge clip.
	if TwigSprite.GRIP.has(sprite.animation) and TwigSprite.GRIP.has(_attack_key):
		weapon_id = &"twig_sword"
	elif sprite.animation in [&"shoot", &"attack_3"]:
		weapon_id = _attack_key
	elif actor.is_simulation_authority():
		var weapon := actor.combat.equipped_weapon()
		weapon_id = weapon.id if weapon != null else &""
	var shooting := sprite.animation == &"shoot"
	var angle := _preview_angle
	if shooting:
		angle = actor.combat.current_bow_angle() if actor.is_simulation_authority() else actor.network_combat.replicated_bow_angle
	var aiming := _preview_active or (shooting and not is_zero_approx(angle))
	bow.follow(sprite, weapon_id, aiming, angle)
	spear.follow(sprite, weapon_id)
	twig.follow(sprite, weapon_id)

func _update_aim_preview(delta: float, target: Vector2) -> void:
	var was_aiming := _preview_active
	_preview_active = false
	if not actor.is_local_player() or not BowSprite.HAND.has(sprite.animation):
		return
	if sprite.animation == &"shoot":
		_preview_active = actor.player_state().perk_effects.bow_aim
		_preview_angle = actor.combat.current_bow_angle() if actor.is_simulation_authority() else actor.network_combat.replicated_bow_angle
		return
	if target == Vector2.ZERO:
		return
	var step := actor.combat.equipped_weapon().attack_combo.step(0)
	var angle := step.aim_angle(target)
	_preview_angle = lerp_angle(_preview_angle, angle, 1.0 - exp(-24.0 * delta)) if was_aiming else angle
	_preview_active = true
	_apply_facing(signf(target.x) if target.x != 0.0 else actor.facing)

func configure(p_actor: PlayerActor) -> void:
	_disconnect_actor()
	_clear_hurt_blink()
	actor = p_actor
	_was_airborne = false
	_land_remaining = 0.0
	_save_sleep_requested = false
	_apply_profile()
	if actor == null:
		set_process(false)
		return
	actor.attack_presented.connect(_on_attack_presented)
	actor.dodge_presented.connect(_on_dodge_presented)
	actor.hurt_presented.connect(_on_hurt_presented)
	if actor.is_local_player():
		SaveManager.save_finished.connect(_on_save_finished)
	set_process(true)
	refresh(0.0)

func _exit_tree() -> void:
	_disconnect_actor()

func _disconnect_actor() -> void:
	if SaveManager.save_finished.is_connected(_on_save_finished):
		SaveManager.save_finished.disconnect(_on_save_finished)
	if actor == null:
		return
	if actor.attack_presented.is_connected(_on_attack_presented):
		actor.attack_presented.disconnect(_on_attack_presented)
	if actor.dodge_presented.is_connected(_on_dodge_presented):
		actor.dodge_presented.disconnect(_on_dodge_presented)
	if actor.hurt_presented.is_connected(_on_hurt_presented):
		actor.hurt_presented.disconnect(_on_hurt_presented)

func _process(delta: float) -> void:
	refresh(delta)

## Public deterministic entry point used by tests and by the render callback.
func refresh(delta: float = 0.0) -> void:
	if actor == null or profile == null:
		return
	if not actor.is_simulation_authority():
		_advance_remote_transient(delta)
	var reaction := actor.hurt.stun if current_transient() == Transient.HURT else DamageContext.Reaction.NONE
	Overhead.display(actor, reaction, 41.0, actor.facing)
	_update_hurt_blink(delta)
	_update_landing(delta)
	_resolve_presentation()
	_update_aim_preview(delta, actor.bow_cursor_target())
	_refresh_weapon()
	if _current_animation != profile.land_animation:
		_land_remaining = 0.0
	if _current_animation != profile.save_sleep_animation:
		_save_sleep_requested = false

func current_animation() -> StringName:
	return _current_animation

func current_frame() -> int:
	return _current_frame

func current_transient() -> Transient:
	if _is_dead():
		return Transient.NONE
	if actor != null and actor.is_simulation_authority():
		if actor.combat_action.is_hurt():
			return Transient.HURT
		if actor.combat_action.is_dodging():
			return Transient.DODGE
		if actor.combat_action.is_attacking():
			return Transient.ATTACK
	return _remote_transient

func current_combo_step() -> int:
	return _attack_combo_step

func _apply_profile() -> void:
	_base_scale = _resolved_base_scale()
	# The visual child carries the whole presentation transform. PlayerActor's
	# own transform stays gameplay-only, which is why swapping in art at a very
	# different pixel size cannot move a hitbox.
	var facing_sign := -1.0 if scale.x < 0.0 else 1.0
	scale = Vector2(facing_sign * _base_scale.x, _base_scale.y)
	if sprite == null or placeholder == null:
		return
	sprite.position = profile.visual_offset if profile != null else Vector2.ZERO
	var has_frames := profile != null and profile.sprite_frames != null
	sprite.visible = has_frames
	placeholder.visible = not has_frames
	if has_frames:
		sprite.sprite_frames = profile.sprite_frames

## Never zero and never negative: a zero scale would make the character vanish
## for a reason no one would look for in a Resource field.
func _resolved_base_scale() -> Vector2:
	if profile == null:
		return Vector2.ONE
	var authored := profile.visual_scale
	if not is_finite(authored.x) or not is_finite(authored.y):
		return Vector2.ONE
	return Vector2(
		maxf(absf(authored.x), PRESENTATION_EPSILON),
		maxf(absf(authored.y), PRESENTATION_EPSILON)
	)

func _resolve_presentation() -> void:
	if _is_dead():
		_apply_animation(profile.death_animation, false, 0)
		_apply_facing(actor.facing)
		return
	if actor.is_simulation_authority():
		if actor.combat_action.is_hurt():
			var hurt_elapsed := actor.hurt.elapsed_seconds()
			_apply_timed_animation(profile.hurt_animation, hurt_elapsed, actor.hurt.active_duration)
			_apply_facing(actor.facing)
			return
		if actor.combat_action.is_dodging():
			_apply_timed_animation(profile.dodge_animation, actor.dodge.elapsed, actor.dodge.total_duration())
			_apply_facing(actor.dodge.direction)
			return
		if actor.combat_action.is_attacking():
			_apply_attack(actor.combat.attack_elapsed())
			_apply_facing(actor.combat.current_attack_facing())
			return
	else:
		match _remote_transient:
			Transient.HURT:
				_apply_timed_animation(profile.hurt_animation, _remote_elapsed, _remote_duration)
				_apply_facing(actor.facing)
				return
			Transient.DODGE:
				_apply_timed_animation(profile.dodge_animation, _remote_elapsed, _remote_duration)
				_apply_facing(_dodge_direction)
				return
			Transient.ATTACK:
				_apply_attack(_remote_elapsed)
				_apply_facing(_attack_facing)
				return
	_apply_locomotion()

func _update_landing(delta: float) -> void:
	_land_remaining = maxf(0.0, _land_remaining - delta)
	var mode := actor.movement.mode
	if mode == MovementComponent.Mode.GROUND and _was_airborne:
		var frame_count := _frame_count(profile.land_animation)
		if frame_count > 0:
			var frames := profile.sprite_frames
			var fps := frames.get_animation_speed(profile.land_animation)
			if fps > 0.0:
				for index in frame_count:
					_land_remaining += frames.get_frame_duration(profile.land_animation, index) / fps
	# AIR alone is not a fall: a remote actor reports AIR until its first
	# snapshot arrives, and playing a landing then would hide its first run.
	# Only an actor that has actually moved vertically in the air can land.
	_was_airborne = mode == MovementComponent.Mode.AIR 			and (_was_airborne or not is_zero_approx(actor.velocity.y))

func _apply_locomotion() -> void:
	var animation := profile.idle_animation
	var ignore_facing := false
	match actor.movement.mode:
		MovementComponent.Mode.CLIMB:
			ignore_facing = profile.climb_ignores_facing
			animation = profile.climb_animation if absf(actor.velocity.y) > PRESENTATION_EPSILON \
					else profile.climb_idle_animation
		MovementComponent.Mode.AIR:
			animation = profile.jump_animation if actor.velocity.y < 0.0 else profile.fall_animation
		MovementComponent.Mode.GROUND:
			if _land_remaining > 0.0:
				animation = profile.land_animation
			elif Vector2(actor.velocity.x, actor.movement.depth_speed).length() > RUN_VELOCITY_THRESHOLD:
				animation = profile.run_animation
			elif _save_sleep_requested and (_current_animation != profile.save_sleep_animation \
					or _restart_requested or sprite.is_playing()):
				animation = profile.save_sleep_animation
	_apply_animation(animation, false, 0)
	_apply_facing(_canonical_facing() if ignore_facing else actor.facing)

func _canonical_facing() -> float:
	return 1.0 if profile.faces_right_by_default else -1.0

func _apply_attack(elapsed: float) -> void:
	var key := _attack_key
	var startup := _attack_startup
	var active := _attack_active
	var recovery := _attack_recovery
	if actor.is_simulation_authority():
		var definition := actor.combat.current_attack_definition()
		if definition != null:
			key = definition.presentation_key
			_attack_key = key
			startup = definition.startup_seconds
			active = definition.active_seconds
			recovery = definition.recovery_seconds
	var binding := profile.attack_binding(key)
	if binding == null:
		_warn_missing(key)
		_apply_animation(profile.idle_animation, false, 0)
		return
	if profile.sprite_frames == null:
		_apply_animation(binding.animation_name, true, 0)
		return
	var frame_count := _frame_count(binding.animation_name)
	if frame_count <= 0:
		_warn_missing(binding.animation_name)
		_apply_animation(profile.idle_animation, false, 0)
		return
	_apply_animation(
		binding.animation_name,
		true,
		attack_frame(elapsed, startup, active, recovery, binding, frame_count)
	)

func _apply_timed_animation(animation: StringName, elapsed: float, duration: float) -> void:
	var frame_count := _frame_count(animation)
	var frame := timed_frame(elapsed, duration, frame_count) if frame_count > 0 else 0
	_apply_animation(animation, true, frame)

func _apply_animation(animation: StringName, timed: bool, frame: int) -> void:
	var changed := animation != _current_animation
	_current_animation = animation
	_current_frame = maxi(0, frame)
	if sprite == null or profile.sprite_frames == null:
		_restart_requested = false
		return
	var resolved := animation
	if resolved.is_empty() or not profile.sprite_frames.has_animation(resolved) \
			or profile.sprite_frames.get_frame_count(resolved) <= 0:
		_warn_missing(resolved)
		resolved = profile.idle_animation
	if resolved.is_empty() or not profile.sprite_frames.has_animation(resolved) \
			or profile.sprite_frames.get_frame_count(resolved) <= 0:
		sprite.visible = false
		placeholder.visible = true
		_restart_requested = false
		return
	if changed or _restart_requested or sprite.animation != resolved:
		sprite.play(resolved)
	if timed:
		sprite.pause()
		sprite.frame = mini(_current_frame, profile.sprite_frames.get_frame_count(resolved) - 1)
	elif changed or _restart_requested:
		sprite.play(resolved)
	_restart_requested = false

func _apply_facing(committed_facing: float) -> void:
	if not is_finite(committed_facing) or committed_facing == 0.0:
		return
	var faces_right := committed_facing > 0.0
	var normal := faces_right == profile.faces_right_by_default
	scale.x = _base_scale.x if normal else -_base_scale.x
	scale.y = _base_scale.y

func _advance_remote_transient(delta: float) -> void:
	if _remote_transient == Transient.NONE or delta <= 0.0:
		return
	_remote_elapsed += delta
	if _remote_elapsed + PRESENTATION_EPSILON >= _remote_duration:
		_remote_transient = Transient.NONE
		_remote_elapsed = 0.0
		_remote_duration = 0.0

func _on_attack_presented(
	_sequence: int,
	facing: float,
	combo_step: int,
	presentation_key: StringName,
	startup_seconds: float,
	active_seconds: float,
	recovery_seconds: float
) -> void:
	_attack_facing = facing
	_attack_combo_step = combo_step
	_attack_key = presentation_key
	_attack_startup = startup_seconds
	_attack_active = active_seconds
	_attack_recovery = recovery_seconds
	_remote_elapsed = 0.0
	_remote_duration = startup_seconds + active_seconds + recovery_seconds
	if not actor.is_simulation_authority():
		_remote_transient = Transient.ATTACK
	_restart_requested = true

func _on_save_finished(success: bool, _message: String) -> void:
	if success and profile != null and _frame_count(profile.save_sleep_animation) > 0:
		_save_sleep_requested = true
		if _current_animation == profile.save_sleep_animation:
			sprite.stop()
			_restart_requested = true

func _on_dodge_presented(_sequence: int, direction: float, duration_seconds: float) -> void:
	_dodge_direction = direction
	_remote_elapsed = 0.0
	_remote_duration = duration_seconds
	if not actor.is_simulation_authority():
		_remote_transient = Transient.DODGE
	_restart_requested = true

func _on_hurt_presented(_sequence: int, duration_seconds: float) -> void:
	if _hurt_blink_elapsed < 0.0:
		_pre_hit_modulate = modulate
	_hurt_blink_elapsed = 0.0
	_remote_elapsed = 0.0
	_remote_duration = duration_seconds
	if not actor.is_simulation_authority():
		_remote_transient = Transient.HURT
	_restart_requested = true

## Hit protection outlasts the hurt pose. Remote players don't tick Health,
## so both views start a visual-only clock from the same confirmed hit.
func _update_hurt_blink(delta: float) -> void:
	if _hurt_blink_elapsed < 0.0:
		return
	_hurt_blink_elapsed += delta
	var duration := actor.health.invulnerability_seconds
	if _is_dead() or _hurt_blink_elapsed + PRESENTATION_EPSILON >= duration:
		_clear_hurt_blink()
		return
	var phase := int(_hurt_blink_elapsed / duration * HURT_BLINK_COUNT * 2)
	if phase == 0:
		modulate = _pre_hit_modulate * HURT_FLASH
	elif phase % 2 == 1:
		modulate = _pre_hit_modulate * HURT_DIM
	else:
		modulate = _pre_hit_modulate

func _clear_hurt_blink() -> void:
	if _hurt_blink_elapsed >= 0.0:
		modulate = _pre_hit_modulate
		_hurt_blink_elapsed = -1.0

func _is_dead() -> bool:
	return actor != null and (actor.is_death_handled() or actor.health.current_health <= 0.0)

func _frame_count(animation: StringName) -> int:
	if profile == null or profile.sprite_frames == null or animation.is_empty() \
			or not profile.sprite_frames.has_animation(animation):
		return 0
	return profile.sprite_frames.get_frame_count(animation)

func _warn_missing(key: StringName) -> void:
	if key.is_empty() or _warned_missing.has(key):
		return
	_warned_missing[key] = true
	print("[PRESENTATION] Missing player animation mapping: %s" % key)

static func timed_frame(elapsed: float, duration: float, frame_count: int) -> int:
	if frame_count <= 1 or not is_finite(elapsed) or not is_finite(duration) or duration <= 0.0:
		return 0
	return _frame_in_range(elapsed / duration, 0, frame_count)

static func attack_frame(
	elapsed: float,
	startup: float,
	active: float,
	recovery: float,
	binding: AttackAnimationBinding,
	frame_count: int
) -> int:
	if binding == null or frame_count <= 0 or not is_finite(elapsed) \
			or startup <= 0.0 or active <= 0.0 or recovery <= 0.0:
		return 0
	if elapsed < startup:
		return _frame_in_range(elapsed / startup, 0, binding.startup_end_frame)
	if elapsed < startup + active:
		return _frame_in_range(
			(elapsed - startup) / active,
			binding.startup_end_frame,
			binding.active_end_frame
		)
	return _frame_in_range(
		(elapsed - startup - active) / recovery,
		binding.active_end_frame,
		frame_count
	)

static func _frame_in_range(progress: float, start: int, end_exclusive: int) -> int:
	var count := end_exclusive - start
	if count <= 0:
		return maxi(0, start)
	var bounded := clampf(progress, 0.0, 0.999999)
	return start + mini(int(floor(bounded * count)), count - 1)
