extends RefCounted
## LocalizationManager, ContentText and LocalizationAudit without any screen.

const SETTINGS := "user://test_localization_settings.cfg"
const BAD_CSV := "user://test_localization_bad.csv"

func run(t: Node) -> void:
	var saved_path := LocalizationManager.settings_path
	LocalizationManager.settings_path = SETTINGS
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))
	_test_supported_languages(t)
	_test_locale_normalization(t)
	_test_system_detection(t)
	_test_switching_and_text(t)
	_test_persistence_and_restart(t)
	_test_content_text(t)
	_test_audit(t)
	LocalizationManager.set_language(LocalizationManager.DEFAULT_LANGUAGE, false)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BAD_CSV))
	LocalizationManager.settings_path = saved_path

func _test_supported_languages(t: Node) -> void:
	var languages := LocalizationManager.get_supported_languages()
	t.assert_true(languages.has("en") and languages.has("ko"), "Korean and English are registered: %s" % [languages])
	t.assert_equal(languages[0], "en", "the default language is listed first")
	t.assert_equal(LocalizationManager.get_language_name("ko"), "한국어", "Korean is named in Korean")
	t.assert_equal(LocalizationManager.get_language_name("en"), "English", "English is named in English")
	t.assert_equal(LocalizationManager.get_language_name("ko_KR"), "한국어", "a regional code finds its language's own name")

func _test_locale_normalization(t: Node) -> void:
	for pair in [["ko-KR", "ko"], ["ko_KR", "ko"], ["ko", "ko"], ["en-US", "en"], ["en_GB", "en"], ["EN", "en"],
			["fr_FR", ""], ["ja", ""], ["", ""], ["  ", ""]]:
		t.assert_equal(LocalizationManager.normalize_locale(pair[0]), pair[1], "locale %s normalizes to '%s'" % pair)

func _test_system_detection(t: Node) -> void:
	t.assert_equal(LocalizationManager.language_for_system_locale("ko_KR", "ko"), "ko", "a Korean system starts in Korean")
	t.assert_equal(LocalizationManager.language_for_system_locale("en_US", "en"), "en", "an American system starts in English")
	t.assert_equal(LocalizationManager.language_for_system_locale("en_GB", "en"), "en", "a British system starts in English")
	t.assert_equal(LocalizationManager.language_for_system_locale("fr_FR", "fr"), "en", "an unsupported system language falls back to English")
	t.assert_equal(LocalizationManager.language_for_system_locale("", ""), "en", "an undetected system language falls back to English")
	t.assert_equal(LocalizationManager.language_for_system_locale("zz", "ko"), "ko", "the language code is tried after the full locale")
	t.assert_equal(LocalizationManager.detect_system_language(),
		LocalizationManager.language_for_system_locale(OS.get_locale(), OS.get_locale_language()), "detection reads the OS locale")
	t.assert_equal(LocalizationManager.resolve_language(LocalizationManager.SYSTEM_LANGUAGE),
		LocalizationManager.detect_system_language(), "the system preference follows the OS")
	t.assert_equal(LocalizationManager.resolve_language("de"), LocalizationManager.detect_system_language(),
		"a saved language that is no longer supported behaves like the system preference")

func _test_switching_and_text(t: Node) -> void:
	t.assert_true(LocalizationManager.set_language("ko", false), "Korean can be chosen")
	t.assert_equal(TranslationServer.get_locale(), "ko", "choosing Korean sets the engine locale")
	t.assert_equal(LocalizationManager.get_current_language(), "ko", "the current language is Korean")
	t.assert_equal(LocalizationManager.text("MENU_NEW_GAME"), "새 게임", "keys translate to Korean")
	t.assert_equal(LocalizationManager.text("HUD_CRAFT", {"item": "베리"}), "제작: 베리", "placeholders are filled after translation")
	t.assert_equal(LocalizationManager.text_n("QUEST_COUNT", "QUEST_COUNT_PLURAL", 3), "퀘스트 3개", "Korean has one plural form")
	t.assert_equal(LocalizationManager.display_message("HUD_PAUSED"), "일시정지됨", "a message that is a key is translated")
	t.assert_equal(LocalizationManager.display_message("Used berry"), "Used berry", "a message that is not a key is shown as it is")
	var reason := CommandResult.make(false, "Quest already started", [], &"quest_already_started")
	t.assert_equal(LocalizationManager.result_text(reason), "이미 시작한 퀘스트입니다", "a result code has a translated reason")
	t.assert_equal(LocalizationManager.result_text(CommandResult.make(false, "Only the server can craft")),
		"Only the server can craft", "a result without a code keeps its message")
	t.assert_true(LocalizationManager.set_language("en-US", false), "a regional English code is accepted")
	t.assert_equal(LocalizationManager.get_language_preference(), "en", "and stored as the supported language")
	t.assert_equal(LocalizationManager.text_n("QUEST_COUNT", "QUEST_COUNT_PLURAL", 1), "1 quest", "English singular")
	t.assert_equal(LocalizationManager.text_n("QUEST_COUNT", "QUEST_COUNT_PLURAL", 2), "2 quests", "English plural")
	t.assert_equal(LocalizationManager.text("NO_SUCH_KEY_ANYWHERE"), "NO_SUCH_KEY_ANYWHERE", "a missing key shows itself, never blank")
	t.assert_true(not LocalizationManager.has_text("NO_SUCH_KEY_ANYWHERE") and LocalizationManager.has_text("UI_SAVE"), "has_text tells keys apart")

func _test_persistence_and_restart(t: Node) -> void:
	t.assert_equal(LocalizationManager.load_preference(), LocalizationManager.SYSTEM_LANGUAGE, "a first launch has no saved language")
	t.assert_true(LocalizationManager.set_language("ko"), "Korean is saved")
	var config := ConfigFile.new()
	config.load(SETTINGS)
	t.assert_equal(config.get_value("localization", "language", ""), "ko", "the settings file records the choice")
	config.set_value("audio", "volume", 0.5)
	config.save(SETTINGS)
	t.assert_true(LocalizationManager.set_language("en"), "English is saved over it")
	config = ConfigFile.new()
	config.load(SETTINGS)
	t.assert_true(config.get_value("audio", "volume", 0.0) == 0.5, "other settings in the file are kept")
	# A restart: the engine starts in some other language and startup applies
	# the saved one.
	LocalizationManager.set_language("ko")
	TranslationServer.set_locale("en")
	LocalizationManager._initialized = false
	t.assert_equal(LocalizationManager.initialize(), "ko", "a restart restores the saved language")
	TranslationServer.set_locale("en")
	t.assert_equal(LocalizationManager.initialize(), "en", "startup applies the saved language once per process")
	LocalizationManager.set_language(LocalizationManager.SYSTEM_LANGUAGE)
	LocalizationManager._initialized = false
	t.assert_equal(LocalizationManager.initialize(), LocalizationManager.detect_system_language(), "the system preference is restored as such")
	t.assert_equal(LocalizationManager.get_language_preference(), LocalizationManager.SYSTEM_LANGUAGE, "and stays a system preference")
	config = ConfigFile.new()
	config.set_value("localization", "language", 3)
	config.save(SETTINGS)
	t.assert_equal(LocalizationManager.load_preference(), LocalizationManager.SYSTEM_LANGUAGE, "a saved value that is not a language code follows the system")
	config = ConfigFile.new()
	config.set_value("localization", "language", "xx_YY")
	config.save(SETTINGS)
	t.assert_equal(LocalizationManager.load_preference(), LocalizationManager.SYSTEM_LANGUAGE, "an unsupported saved language follows the system")
	LocalizationManager.set_language(LocalizationManager.DEFAULT_LANGUAGE, false)

func _test_content_text(t: Node) -> void:
	var berry := ContentRegistry.get_item(&"berry")
	var quest := ContentRegistry.get_definition(&"sewer_supplies") as QuestDefinition
	LocalizationManager.set_language("ko", false)
	t.assert_equal(ContentText.display_name(berry), "야생 베리", "item names follow the language")
	t.assert_equal(ContentText.description(quest), "마일로가 작업대 보수에 쓸 예비 부품을 부탁했다. 하수도에서 녹슨 고철 3개를 모으자. 작업대가 아직 0단계라면 1단계로 강화하자.", "quest text follows the language")
	t.assert_equal(ContentText.objective(quest, quest.objectives[0]), "하수도에서 녹슨 고철 확보하기", "objective text follows the language")
	t.assert_equal(ContentText.npc_name(&"milo"), "마일로", "resident names follow the language")
	t.assert_equal(ContentText.name_of(&"forest_region"), "숲길", "any content id resolves to its name")
	t.assert_equal(ContentText.name_of(&"skill_sprint"), "질주", "skill names follow the language")
	t.assert_equal(ContentText.name_of(&"effect_skill_guard"), "수비 태세", "skill effects have Korean names")
	var target := InteractionTarget.new()
	target.prompt = "PROMPT_GATHER"
	target.prompt_args = {"item": &"berry", "quantity": 2}
	t.assert_equal(target.display_prompt(), "야생 베리 채집 x2", "a prompt resolves content ids when shown")
	LocalizationManager.set_language("en", false)
	t.assert_equal(target.display_prompt(), "Gather Wild Berry x2", "and again after a language change")
	target.free()
	t.assert_equal(ContentText.display_name(berry), berry.display_name, "English text matches the authored text")
	t.assert_equal(ContentText.name_of(&"skill_guard"), "Guard Stance", "skill names switch back to English")
	t.assert_equal(ContentText.name_of(&"effect_skill_sprint"), "Sprint", "skill effects have English names")
	var unlisted := berry.duplicate() as ItemDefinition
	unlisted.id = &"unlisted_test_item"
	unlisted.display_name = "Unlisted"
	t.assert_equal(ContentText.display_name(unlisted), "Unlisted", "content without a key shows its authored text")
	t.assert_equal(ContentText.key(berry, &"display_name"), "ITEM_BERRY_NAME", "content keys follow the convention")
	t.assert_equal(ContentText.key(berry, &"id"), "", "only displayed fields have keys")

func _test_audit(t: Node) -> void:
	var audit := LocalizationAudit.new()
	t.assert_true(audit.run(), "the shipped translations pass the audit: %s" % [audit.errors])
	t.assert_true(audit.unused.is_empty(), "every shipped key is used: %s" % [audit.unused])
	var bytes := PackedByteArray([0xEF, 0xBB, 0xBF])
	bytes.append_array(("keys,?plural,en,ko\n"
		+ "UI_SAVE,,Save,저장\n"
		+ "UI_SAVE,,Save again,다시 저장\n"
		+ "MENU_EMPTY,,Only English,\n"
		+ "HUD_WRONG,,Hello {name},안녕 {nmae}\n"
		+ "HUD_PRINTF,,Count %d,개수 %d\n"
		+ "bad_key,,Bad,나쁨\n"
		+ "QUEST_COUNT,QUEST_COUNT_PLURAL,{count} quest,퀘스트 {count}개\n").to_utf8_buffer())
	var file := FileAccess.open(BAD_CSV, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()
	t.assert_true(not audit.run(BAD_CSV), "a broken table fails the audit")
	var report := "\n".join(audit.errors)
	for expected in ["BOM", "duplicates key UI_SAVE", "MENU_EMPTY has no ko translation", "HUD_WRONG (ko) placeholders",
			"HUD_PRINTF (en) uses a %", "key bad_key must be UPPER_SNAKE_CASE", "QUEST_COUNT needs 2 plural forms in en",
			"references MENU_NEW_GAME"]:
		t.assert_true(report.contains(expected), "the audit reports: %s" % expected)
