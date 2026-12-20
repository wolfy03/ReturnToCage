extends RefCounted
## S6: the HUD's two skill slots read the model and change nothing. Fixed
## deltas only: GameSession frame processing and the actor's physics are paused,
## and the bar is refreshed explicitly.

const PLAYER_SCENE := preload("res://gameplay/actors/player/player.tscn")
const HUD_SCRIPT := preload("res://ui/game_hud.gd")

var _paths: Array[String] = []

func run(t: Node) -> void:
	var was_processing := GameSession.is_processing()
	GameSession.set_process(false)
	NetworkManager.leave_game()
	GameSession.start_new_game()
	var layer := Node2D.new()
	t.add_child(layer)
	var actor := await _spawn(t, layer)
	var hud := HUD_SCRIPT.new() as CanvasLayer
	t.add_child(hud)
	await t.get_tree().process_frame
	var bar: SkillSlotBar = hud.skill_bar
	t.assert_true(bar != null and bar.get_parent() != null, "the HUD builds a skill slot bar")
	hud._bind_player(actor)
	bar.set_process(false)
	t.assert_equal(bar.bound_actor, actor, "binding the HUD player binds the skill bar")
	_test_new_game(t, bar, actor)
	_test_sprint_display(t, bar, actor)
	_test_feedback(t, bar, actor)
	_test_language(t, bar)
	_test_rebinding(t, hud, bar, actor)
	await _test_save_load(t, layer, hud, bar)
	hud._on_session_ended("test")
	t.assert_true(bar.bound_actor == null and bar.slot_text(1).is_empty(), "session end unbinds the skill bar")
	hud.queue_free()
	layer.queue_free()
	await t.get_tree().process_frame
	_cleanup()
	GameSession.set_process(was_processing)
	GameSession.start_new_game()

func _spawn(t: Node, layer: Node) -> PlayerActor:
	var actor := PLAYER_SCENE.instantiate() as PlayerActor
	actor.setup_player(GameSession.get_local_peer_id())
	layer.add_child(actor)
	await t.get_tree().process_frame
	actor.set_physics_process(false)
	return actor

func _test_new_game(t: Node, bar: SkillSlotBar, actor: PlayerActor) -> void:
	bar.refresh()
	t.assert_equal([bar.slot_state(1), bar.slot_state(2)], [SkillSlotBar.STATE_READY, SkillSlotBar.STATE_LOCKED], "a new game shows 1 ready and 2 locked")
	t.assert_equal(bar.slot_text(1), "[1] Sprint · Stamina 20 · Ready", "slot 1 shows key, name, cost and state")
	t.assert_equal(bar.slot_text(2), "[2] Guard Stance · Stamina 25 · Locked", "slot 2 shows the locked state")
	var stamina := actor.combat.current_stamina()
	actor.combat.combat_runtime.apply_values(10.0, 100.0)
	bar.refresh()
	t.assert_equal(bar.slot_state(1), SkillSlotBar.STATE_NO_STAMINA, "too little stamina is its own state")
	actor.combat.combat_runtime.apply_values(stamina, 100.0)
	bar.refresh()

func _test_sprint_display(t: Node, bar: SkillSlotBar, actor: PlayerActor) -> void:
	var before := GameSession.export_persistent_state()
	bar.refresh()
	t.assert_equal(GameSession.export_persistent_state(), before, "reading the slots changes nothing")
	actor.input.skill_requested.emit(1)
	bar.refresh()
	t.assert_equal([bar.slot_state(1), bar.slot_seconds(1)], [SkillSlotBar.STATE_ACTIVE, [4, 12] as Array[int]],
		"after use the effect and the cooldown show together")
	t.assert_equal(bar.slot_text(1), "[1] Sprint · Stamina 20 · Active 4s · Cooldown 12s", "both times are shown")
	var writes := bar.text_writes
	bar.refresh()
	bar.refresh()
	t.assert_equal(bar.text_writes, writes, "an unchanged display is not rewritten")
	GameSession._process(0.25)
	bar.refresh()
	t.assert_equal(bar.text_writes, writes, "a change below a shown second is not rewritten")
	GameSession._process(3.75)
	bar.refresh()
	t.assert_equal([bar.slot_state(1), bar.slot_seconds(1)], [SkillSlotBar.STATE_COOLDOWN, [0, 8] as Array[int]],
		"after 4 s the effect is gone and 8 s of cooldown show")
	t.assert_equal(bar.slot_text(1), "[1] Sprint · Stamina 20 · Cooldown 8s", "the cooldown line")
	t.assert_true(bar.text_writes > writes, "a changed display is rewritten")

func _test_feedback(t: Node, bar: SkillSlotBar, actor: PlayerActor) -> void:
	actor.input.skill_requested.emit(2)
	t.assert_equal([bar.feedback_kind, bar.get_node("Feedback").text], [&"refused", "Skill is locked"], "a locked press shows a short reason")
	actor.input.skill_requested.emit(1)
	t.assert_equal([bar.feedback_kind, bar.get_node("Feedback").text], [&"refused", "Not ready yet"], "a cooling press shows its reason")
	actor.player_state().skills.reset()
	actor.input.skill_requested.emit(1)
	t.assert_equal([bar.feedback_kind, bar.get_node("Feedback").text], [&"used", "Sprint!"], "a success is shown apart from refusals")
	bar._process(SkillSlotBar.FEEDBACK_SECONDS + 0.1)
	t.assert_equal([bar.feedback_kind, bar.get_node("Feedback").text], [&"", ""], "the feedback fades")
	for code in [SkillUseResult.Code.NO_STAMINA, SkillUseResult.Code.BUSY, SkillUseResult.Code.NOT_ALIVE]:
		t.assert_true(not SkillSlotBar.refusal_text(code).is_empty(), "refusal %s has a text" % code)

func _test_language(t: Node, bar: SkillSlotBar) -> void:
	LocalizationManager.set_language("ko", false)
	bar.refresh()
	t.assert_equal(bar.slot_text(2), "[2] 수비 태세 · 기력 25 · 잠김", "Korean slot text")
	t.assert_true(bar.slot_text(1).contains("대기"), "Korean cooldown text")
	LocalizationManager.set_language(LocalizationManager.DEFAULT_LANGUAGE, false)
	bar.refresh()
	t.assert_equal(bar.slot_text(2), "[2] Guard Stance · Stamina 25 · Locked", "English again after switching back")

func _test_rebinding(t: Node, hud: CanvasLayer, bar: SkillSlotBar, actor: PlayerActor) -> void:
	hud._bind_player(null)
	actor.player_state().skills.reset()
	actor.input.skill_requested.emit(2)
	t.assert_equal(bar.feedback_kind, &"", "an unbound actor's events are ignored")
	hud._bind_player(actor)

func _test_save_load(t: Node, layer: Node, hud: CanvasLayer, bar: SkillSlotBar) -> void:
	var actor := bar.bound_actor
	actor.player_state().skills.reset()
	actor.combat.combat_runtime.apply_values(100.0, 100.0)
	actor.input.skill_requested.emit(1)
	GameSession._process(2.0)
	var path := "user://skill_hud_%d_%d.json" % [Time.get_ticks_usec(), randi()]
	_paths.append(path)
	t.assert_true(SaveManager.save_game(path), "a settlement save with a running sprint")
	actor.queue_free()
	await t.get_tree().process_frame
	GameSession.start_new_game()
	t.assert_true(SaveManager.load_game(path), "the save loads")
	var loaded := await _spawn(t, layer)
	hud._bind_player(loaded)
	bar.refresh()
	var state := loaded.player_state()
	t.assert_equal([bar.slot_state(1), bar.slot_seconds(1)], [SkillSlotBar.STATE_ACTIVE, [2, 10] as Array[int]], "after load the HUD shows 2 s and 10 s")
	t.assert_equal(bar.slot_seconds(1), [int(ceilf(state.effects.active_effects.values().filter(func(a: ActiveEffect) -> bool:
		return String(a.source_id).begins_with("skill:"))[0].remaining)), int(ceilf(state.skills.remaining(&"skill_sprint")))] as Array[int],
		"the HUD matches the loaded model")

func _cleanup() -> void:
	for path in _paths:
		for suffix in ["", SaveManager.BACKUP_SUFFIX, SaveManager.TEMP_SUFFIX, SaveManager.BACKUP_ROLLBACK_SUFFIX, SaveManager.CORRUPT_SUFFIX]:
			if FileAccess.file_exists(path + suffix):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix))
