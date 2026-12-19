class_name LocalizationManager
extends RefCounted
## The language this installation shows its text in.
##
## Language is a local presentation preference: it is not session or Save
## state, it is never replicated, and changing it never touches gameplay. That
## is why this is a static helper and not an autoload (CLAUDE.md §1): the
## current locale lives in TranslationServer, the preference lives in
## `user://settings.cfg`, and the engine itself tells every node about a change
## with NOTIFICATION_TRANSLATION_CHANGED. Controls whose text is a translation
## key update on their own; code that formats text refreshes on that
## notification.
##
## Supported languages come from the registered translations
## (Project Settings > Localization > Translations), so adding a column to
## `res://localization/translations.csv` and registering its output adds a
## language without changing code. See docs/localization.md.

## Shown when the system language cannot be detected or is not supported. It is
## also the project's fallback locale: the game's authored text is English.
const DEFAULT_LANGUAGE := "en"
## Preference value meaning "follow the operating system language".
const SYSTEM_LANGUAGE := "system"
const SETTINGS_PATH := "user://settings.cfg"
const SETTINGS_SECTION := "localization"
const SETTINGS_KEY := "language"
## Every language names itself under this key, in its own script.
const NATIVE_NAME_KEY := "LANGUAGE_NATIVE_NAME"
## Translation keys: upper-case words joined by underscores.
const KEY_PATTERN := "^[A-Z][A-Z0-9]*(_[A-Z0-9]+)+$"

## Tests point this at an isolated file; production keeps SETTINGS_PATH.
static var settings_path: String = SETTINGS_PATH
static var _preference: String = SYSTEM_LANGUAGE
static var _initialized := false
static var _key_regex: RegEx

## Applies the saved preference, or the system language when none is saved.
## Startup calls it before the first screen is shown. Only the first call in a
## process applies anything: a language already chosen in this process (a
## second AppRoot in a test, or a harness that pinned one) is kept.
static func initialize() -> String:
	if not _initialized:
		_initialized = true
		_preference = load_preference()
		TranslationServer.set_locale(resolve_language(_preference))
	return get_current_language()

## Applies a preference (a supported locale or SYSTEM_LANGUAGE) at once and,
## when persist is set, remembers it for the next launch. Returns false for an
## unsupported preference or a settings file that cannot be written.
static func set_language(preference: String, persist: bool = true) -> bool:
	var normalized := SYSTEM_LANGUAGE if preference == SYSTEM_LANGUAGE else normalize_locale(preference)
	if normalized.is_empty():
		push_error("Unsupported language: %s" % preference)
		return false
	_preference = normalized
	_initialized = true
	var locale := resolve_language(normalized)
	if TranslationServer.get_locale() != locale:
		TranslationServer.set_locale(locale)
	return save_preference(normalized) if persist else true

## The language text is shown in now, as a supported locale code.
static func get_current_language() -> String:
	var current := normalize_locale(TranslationServer.get_locale())
	return current if not current.is_empty() else DEFAULT_LANGUAGE

## What the player chose: a supported locale or SYSTEM_LANGUAGE.
static func get_language_preference() -> String:
	return _preference

## Supported locales, the default language first.
static func get_supported_languages() -> PackedStringArray:
	var languages := PackedStringArray()
	for locale in TranslationServer.get_loaded_locales():
		var code := TranslationServer.standardize_locale(locale)
		if not code.is_empty() and not languages.has(code):
			languages.append(code)
	languages.sort()
	if languages.has(DEFAULT_LANGUAGE):
		languages.remove_at(languages.find(DEFAULT_LANGUAGE))
		languages.insert(0, DEFAULT_LANGUAGE)
	return languages

## A language's name in its own script ("한국어", "English"), so a player can
## find their language whatever the current one is.
static func get_language_name(locale: String) -> String:
	var code := normalize_locale(locale)
	if not code.is_empty():
		for translation in TranslationServer.get_translations():
			if TranslationServer.standardize_locale(translation.locale) == code:
				var native := String(translation.get_message(NATIVE_NAME_KEY))
				if not native.is_empty():
					return native
	return TranslationServer.get_locale_name(locale)

## The supported locale that best matches any locale code ("ko-KR" → "ko",
## "en_GB" → "en"), using the engine's own locale matching. Empty when none
## matches.
static func normalize_locale(locale: String) -> String:
	var parts := locale.strip_edges().replace("-", "_").split("_")
	if parts[0].is_empty():
		return ""
	# Language codes are lower case ("EN-us" is "en_US").
	parts[0] = parts[0].to_lower()
	var standard := TranslationServer.standardize_locale("_".join(parts))
	var best := ""
	var best_score := 0
	for supported in get_supported_languages():
		var score := TranslationServer.compare_locales(standard, supported)
		if score > best_score:
			best = supported
			best_score = score
	return best

## The operating system language when it is supported, else DEFAULT_LANGUAGE.
static func detect_system_language() -> String:
	return language_for_system_locale(OS.get_locale(), OS.get_locale_language())

## Detection rule, separate from OS so tests can drive it: the full system
## locale first, then its language code, then DEFAULT_LANGUAGE.
static func language_for_system_locale(system_locale: String, system_language: String) -> String:
	var detected := normalize_locale(system_locale)
	if detected.is_empty():
		detected = normalize_locale(system_language)
	return detected if not detected.is_empty() else DEFAULT_LANGUAGE

## The locale a preference stands for. A saved language that is no longer
## supported behaves like SYSTEM_LANGUAGE.
static func resolve_language(preference: String) -> String:
	if preference != SYSTEM_LANGUAGE:
		var chosen := normalize_locale(preference)
		if not chosen.is_empty():
			return chosen
	return detect_system_language()

## The saved preference, or SYSTEM_LANGUAGE when there is none or it is not
## usable. A missing or unreadable settings file is a first launch, not an error.
static func load_preference() -> String:
	var config := ConfigFile.new()
	if not FileAccess.file_exists(settings_path) or config.load(settings_path) != OK:
		return SYSTEM_LANGUAGE
	var value: Variant = config.get_value(SETTINGS_SECTION, SETTINGS_KEY, SYSTEM_LANGUAGE)
	if not value is String or value == SYSTEM_LANGUAGE:
		return SYSTEM_LANGUAGE
	var normalized := normalize_locale(value)
	return normalized if not normalized.is_empty() else SYSTEM_LANGUAGE

## Writes the preference, keeping any other settings already in the file.
static func save_preference(preference: String) -> bool:
	var config := ConfigFile.new()
	if FileAccess.file_exists(settings_path) and config.load(settings_path) != OK:
		config = ConfigFile.new()
	config.set_value(SETTINGS_SECTION, SETTINGS_KEY, preference)
	var error := config.save(settings_path)
	if error != OK:
		push_error("Cannot save language setting to %s: %s" % [settings_path, error_string(error)])
		return false
	return true

## Translated text for key, with {name} placeholders filled from args.
static func text(key: String, args: Dictionary = {}) -> String:
	var translated := String(TranslationServer.translate(key))
	return translated.format(args) if not args.is_empty() else translated

## Plural-aware text: the CSV's ?plural column gives plural_key, and the
## language's own plural rules choose the form. {count} is always filled.
static func text_n(key: String, plural_key: String, count: int, args: Dictionary = {}) -> String:
	var values := args.duplicate()
	values["count"] = count
	return String(TranslationServer.translate_plural(key, plural_key, count)).format(values)

## True when key has a translation in the current language or the fallback.
static func has_text(key: String) -> bool:
	return is_key(key) and String(TranslationServer.translate(key)) != key

## Player-facing form of a message that may be a translation key. Text that is
## not a key (gameplay services still produce English diagnostics) is shown
## unchanged.
static func display_message(message: String) -> String:
	return text(message) if is_key(message) else message

## A command result for display: a translated reason for its code when one
## exists, otherwise its message.
static func result_text(result: CommandResult) -> String:
	if result == null:
		return ""
	if not result.code.is_empty():
		var key := "REASON_" + String(result.code).to_upper()
		if has_text(key):
			return text(key)
	return display_message(result.message)

static func is_key(value: String) -> bool:
	if _key_regex == null:
		_key_regex = RegEx.create_from_string(KEY_PATTERN)
	return _key_regex.search(value) != null
