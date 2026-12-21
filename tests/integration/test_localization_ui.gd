extends RefCounted
## Switching language from the settings screen updates what is already on
## screen, is saved, and leaves the game itself alone.

const SETTINGS := "user://test_localization_ui_settings.cfg"

func run(t: Node) -> void:
	var saved_path := LocalizationManager.settings_path
	LocalizationManager.settings_path = SETTINGS
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))
	LocalizationManager.set_language(LocalizationManager.DEFAULT_LANGUAGE, false)
	await _test_settings_panel(t)
	await _test_open_screens_follow(t)
	LocalizationManager.set_language(LocalizationManager.DEFAULT_LANGUAGE, false)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))
	LocalizationManager.settings_path = saved_path

func _index_of(option: OptionButton, value: String) -> int:
	for index in option.item_count:
		if option.get_item_metadata(index) == value:
			return index
	return -1

func _choose(option: OptionButton, value: String) -> void:
	var index := _index_of(option, value)
	option.select(index)
	option.item_selected.emit(index)

func _test_settings_panel(t: Node) -> void:
	var panel := (load("res://ui/settings/settings_panel.tscn") as PackedScene).instantiate() as SettingsPanel
	t.add_child(panel)
	await t.get_tree().process_frame
	panel.open()
	t.assert_true(panel.is_open() and LocalInputContext.is_gameplay_blocked(), "the settings screen opens and holds gameplay input")
	panel.tabs.select(SettingsTabs.Page.LANGUAGE)
	t.assert_true(panel.language_option.is_visible_in_tree(), "language is inline on the language tab")
	var option := panel.language_option
	var names := []
	for index in option.item_count:
		names.append(option.get_item_text(index))
	t.assert_equal(option.get_item_metadata(0), LocalizationManager.SYSTEM_LANGUAGE, "the first entry follows the system")
	t.assert_true(names.has("English") and names.has("한국어"), "each language is listed by its own name: %s" % [names])
	var title := panel.get_node("Overlay/Center/Panel/Margin/Content/Title") as Label
	t.assert_equal(title.atr(title.text), "Settings", "the screen starts in English")
	_choose(option, "ko")
	await t.get_tree().process_frame
	t.assert_equal(TranslationServer.get_locale(), "ko", "choosing Korean applies at once")
	t.assert_equal(title.atr(title.text), "설정", "the open screen is shown in Korean")
	t.assert_equal(panel.close_button.atr(panel.close_button.text), "닫기", "its buttons too")
	t.assert_equal(option.get_item_text(0), LocalizationManager.text("SETTINGS_LANGUAGE_SYSTEM",
		{"language": LocalizationManager.get_language_name(LocalizationManager.detect_system_language())}), "the system entry is captioned in Korean")
	t.assert_equal(option.get_item_metadata(option.selected), "ko", "Korean stays selected after the list is rebuilt")
	t.assert_equal(LocalizationManager.load_preference(), "ko", "the choice is saved for the next launch")
	_choose(option, "en")
	await t.get_tree().process_frame
	t.assert_equal(title.atr(title.text), "Settings", "switching back to English updates the screen again")
	t.assert_equal(LocalizationManager.load_preference(), "en", "and is saved")
	_choose(option, LocalizationManager.SYSTEM_LANGUAGE)
	await t.get_tree().process_frame
	t.assert_equal(LocalizationManager.load_preference(), LocalizationManager.SYSTEM_LANGUAGE, "the system choice is saved as such")
	t.assert_equal(LocalizationManager.get_current_language(), LocalizationManager.detect_system_language(), "and follows the OS language")
	panel.close()
	t.assert_true(not panel.is_open() and not LocalInputContext.is_gameplay_blocked(), "closing releases gameplay input")
	panel.queue_free()
	await t.get_tree().process_frame

## Screens that format text refresh on the engine's translation notification,
## and a language change touches no game state.
func _test_open_screens_follow(t: Node) -> void:
	LocalizationManager.set_language("en", false)
	var label := Label.new()
	label.text = "MENU_NEW_GAME"
	t.add_child(label)
	var journal := QuestJournalPanel.new()
	t.add_child(journal)
	journal.build(false)
	journal.display([], &"", true, false)
	var window := (load("res://ui/inventory/inventory_window.tscn") as PackedScene).instantiate() as InventoryWindow
	t.add_child(window)
	await t.get_tree().process_frame
	var state_before := _game_state()
	t.assert_equal(journal._summary.text, "0 quests", "the journal summary starts in English")
	t.assert_equal(window.tab_buttons[0].text, "Equip 0", "inventory tabs start in English")
	LocalizationManager.set_language("ko", false)
	await t.get_tree().process_frame
	journal.display([], &"", true, false)
	t.assert_equal(label.atr(label.text), "새 게임", "a key caption follows the language on its own")
	t.assert_equal(journal._summary.text, "퀘스트 0개", "formatted journal text is rebuilt in Korean")
	t.assert_equal(window.tab_buttons[0].text, "장비 0", "formatted inventory tabs refresh on the notification")
	LocalizationManager.set_language("en", false)
	await t.get_tree().process_frame
	t.assert_equal(window.tab_buttons[0].text, "Equip 0", "and back")
	t.assert_equal(_game_state(), state_before, "changing language leaves the session, inventory and quests alone")
	for node: Node in [label, journal, window]:
		node.queue_free()
	await t.get_tree().process_frame

func _game_state() -> Array:
	return [GameSession.session_id, GameSession.phase, GameSession.difficulty.id,
		GameSession.settlement.storage.to_slot_dict() if GameSession.settlement != null else {},
		GameSession.progression.shared_quest_states.keys() if GameSession.progression != null else []]
