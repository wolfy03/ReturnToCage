class_name LocalizationAudit
extends RefCounted
## Quality checks for res://localization/translations.csv and its use.
##
## errors fail validation: encoding, header, key format, duplicate keys,
## missing or empty translations (plural forms included), placeholder
## mismatches, unregistered or stale imported translations, content without
## its keys, and keys that code references but the CSV lacks.
## unused is a report only: a key no code or content references may still be
## needed (REASON_ keys are looked up from result codes), so nothing removes it.

const CSV_PATH := "res://localization/translations.csv"
const TRANSLATION_PATH := "res://localization/translations.%s.translation"
## The purposes a key may name with its first word.
const PREFIXES := [
	"UI", "MENU", "HUD", "SETTINGS", "LANGUAGE", "IDENTITY", "MULTIPLAYER", "QUEST", "ACHIEVEMENT", "DIALOGUE",
	"INVENTORY", "EQUIPMENT", "ITEM", "STAT", "PROMPT", "SIGN", "SYSTEM", "REASON", "NPC", "ENEMY", "FACILITY",
	"REGION", "EXIT", "EFFECT", "SKILL", "DIFFICULTY", "PERK", "CONSTELLATION", "PARK",
]
## Keys looked up by a composed name, not a literal.
const DYNAMIC_PREFIXES := ["REASON_"]
## Code is scanned for literal keys; tests may name keys that do not exist.
const SCAN_ROOTS := ["res://autoload", "res://core", "res://data", "res://gameplay", "res://presentation",
	"res://ui", "res://world", "res://devtools", "res://park3d"]

var errors: PackedStringArray = []
var unused: PackedStringArray = []
var locales: PackedStringArray = []
## key -> {"plural": String, "forms": {locale: PackedStringArray}}
var entries: Dictionary = {}
var referenced: Dictionary = {}

func run(csv_path: String = CSV_PATH) -> bool:
	errors.clear()
	unused.clear()
	locales.clear()
	entries.clear()
	referenced.clear()
	if not _read_csv(csv_path):
		return false
	_check_translations()
	_check_registration()
	_check_imports()
	_check_content()
	_check_code_references()
	_report_unused()
	return errors.is_empty()

func _fail(message: String) -> void:
	errors.append(message)

func _read_csv(path: String) -> bool:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		_fail("Cannot read %s" % path)
		return false
	if bytes.size() >= 3 and bytes[0] == 0xEF and bytes[1] == 0xBB and bytes[2] == 0xBF:
		_fail("%s starts with a UTF-8 BOM; save it as UTF-8 without BOM" % path)
	var text := bytes.get_string_from_utf8()
	if text.to_utf8_buffer() != bytes:
		_fail("%s is not valid UTF-8" % path)
	if text.contains("\r"):
		_fail("%s uses CR line endings; use LF" % path)
	var file := FileAccess.open(path, FileAccess.READ)
	var header := file.get_csv_line()
	if header.is_empty() or header[0] != "keys":
		_fail("%s: the first column must be 'keys'" % path)
		return false
	var plural_column := -1
	var locale_columns: Dictionary[int, String] = {}
	for column in range(1, header.size()):
		var name := header[column].strip_edges()
		if name == "?plural":
			plural_column = column
		elif name.begins_with("?"):
			continue
		elif TranslationServer.standardize_locale(name) != name:
			_fail("%s: column '%s' is not a standard locale code" % [path, name])
		else:
			locale_columns[column] = name
			locales.append(name)
	if not locales.has(LocalizationManager.DEFAULT_LANGUAGE):
		_fail("%s has no '%s' column (the fallback language)" % [path, LocalizationManager.DEFAULT_LANGUAGE])
	var line := 1
	var current := ""
	while not file.eof_reached():
		var row := file.get_csv_line()
		line += 1
		if row.size() == 1 and row[0].is_empty():
			continue
		if row.size() != header.size():
			_fail("%s:%d has %d cells; the header has %d" % [path, line, row.size(), header.size()])
			continue
		var key := row[0].strip_edges()
		if key.is_empty():
			# A further plural form of the key above.
			if current.is_empty() or entries[current].plural.is_empty():
				_fail("%s:%d has no key" % [path, line])
				continue
			for column in locale_columns:
				var form := row[column]
				if not form.is_empty():
					entries[current].forms[locale_columns[column]].append(form)
			continue
		current = key
		if entries.has(key):
			_fail("%s:%d duplicates key %s" % [path, line, key])
			current = ""
			continue
		if not LocalizationManager.is_key(key) or not key.get_slice("_", 0) in PREFIXES:
			_fail("%s:%d key %s must be UPPER_SNAKE_CASE with a known prefix (%s)" % [path, line, key, ", ".join(PREFIXES)])
		var plural := row[plural_column].strip_edges() if plural_column >= 0 else ""
		var forms := {}
		for column in locale_columns:
			forms[locale_columns[column]] = PackedStringArray([row[column]])
		entries[key] = {"plural": plural, "forms": forms, "line": line}
	return true

func _check_translations() -> void:
	for key: String in entries:
		var entry: Dictionary = entries[key]
		var required := _placeholders(entry.forms.get(LocalizationManager.DEFAULT_LANGUAGE, PackedStringArray([""]))[0])
		for locale in locales:
			var forms: PackedStringArray = entry.forms[locale]
			var needed := _plural_count(locale) if not entry.plural.is_empty() else 1
			if forms.is_empty() or forms[0].strip_edges().is_empty():
				_fail("%s has no %s translation" % [key, locale])
				continue
			if forms.size() < needed:
				_fail("%s needs %d plural forms in %s; it has %d" % [key, needed, locale, forms.size()])
			for form in forms:
				if form.strip_edges() != form:
					_fail("%s (%s) has leading or trailing spaces" % [key, locale])
				if form.count("{") != form.count("}"):
					_fail("%s (%s) has unbalanced braces: %s" % [key, locale, form])
				if RegEx.create_from_string("%[-+ 0#]*[0-9.]*[sdifxXc]").search(form) != null:
					_fail("%s (%s) uses a %% format; use {name} placeholders" % [key, locale])
				var found := _placeholders(form)
				if not entry.plural.is_empty():
					# Plural forms may leave {count} implicit in one form ("one item").
					found.erase("count")
					var expected := required.duplicate()
					expected.erase("count")
					if found != expected:
						_fail("%s (%s) placeholders %s differ from %s" % [key, locale, found, expected])
				elif found != required:
					_fail("%s (%s) placeholders %s differ from %s" % [key, locale, found, required])

static func _placeholders(text: String) -> Array:
	var names := []
	for match in RegEx.create_from_string("\\{([a-z_][a-z0-9_]*)\\}").search_all(text):
		if not names.has(match.get_string(1)):
			names.append(match.get_string(1))
	names.sort()
	return names

static func _plural_count(locale: String) -> int:
	var rules := TranslationServer.get_plural_rules(locale)
	var found := RegEx.create_from_string("nplurals\\s*=\\s*(\\d+)").search(rules)
	return int(found.get_string(1)) if found != null else 2

func _check_registration() -> void:
	var registered: PackedStringArray = ProjectSettings.get_setting("internationalization/locale/translations", PackedStringArray())
	for locale in locales:
		if not registered.has(TRANSLATION_PATH % locale):
			_fail("Project Settings > Localization > Translations lacks %s" % (TRANSLATION_PATH % locale))
	var fallback := String(ProjectSettings.get_setting("internationalization/locale/fallback", ""))
	if fallback != LocalizationManager.DEFAULT_LANGUAGE:
		_fail("The fallback locale is '%s'; expected '%s'" % [fallback, LocalizationManager.DEFAULT_LANGUAGE])
	var supported := LocalizationManager.get_supported_languages()
	for locale in locales:
		if not supported.has(locale):
			_fail("%s is not loaded at runtime" % locale)

## The committed .translation files must match the CSV: an edit that was never
## re-imported would ship old text.
func _check_imports() -> void:
	for locale in locales:
		var translation := load(TRANSLATION_PATH % locale) as Translation
		if translation == null:
			_fail("Cannot load %s; import the CSV in the editor" % (TRANSLATION_PATH % locale))
			continue
		var imported := {}
		for key in translation.get_message_list():
			imported[String(key)] = true
		for key: String in entries:
			var entry: Dictionary = entries[key]
			var forms: PackedStringArray = entry.forms[locale]
			if forms.is_empty() or forms[0].is_empty():
				continue
			if not imported.has(key):
				_fail("%s (%s) is in the CSV but not in the imported translation; re-import" % [key, locale])
			elif entry.plural.is_empty() and String(translation.get_message(key)) != forms[0].c_unescape():
				_fail("%s (%s) differs from the imported translation; re-import" % [key, locale])
			elif not entry.plural.is_empty() and locale == LocalizationManager.DEFAULT_LANGUAGE:
				# English: form 0 is n == 1, form 1 every other n.
				for form in mini(forms.size(), 2):
					if String(translation.get_plural_message(key, entry.plural, 1 + form)) != forms[form].c_unescape():
						_fail("%s (%s) plural form %d differs from the imported translation; re-import" % [key, locale, form])
		for key: String in imported:
			if not entries.has(key):
				_fail("%s (%s) is imported but not in the CSV; re-import" % [key, locale])

func _check_content() -> void:
	var npcs := {}
	for definition in ContentRegistry.all_definitions():
		var keys := ContentText.expected_keys(definition)
		for key: String in keys:
			referenced[key] = true
			if not entries.has(key):
				_fail("%s %s has no translation key %s" % [definition.get_script().get_global_name(), definition.id, key])
				continue
			var english: String = entries[key].forms[LocalizationManager.DEFAULT_LANGUAGE][0].c_unescape()
			if english != keys[key]:
				_fail("%s (en) '%s' differs from the authored text '%s' of %s" % [key, english, keys[key], definition.id])
		if definition is QuestDefinition:
			for objective in definition.objectives:
				if objective != null and objective.type == QuestObjectiveDefinition.ObjectiveType.TALK_TO_NPC:
					npcs[objective.target_id] = true
			for npc in [definition.offer_npc_id, definition.report_npc_id]:
				if not npc.is_empty():
					npcs[npc] = true
	for key in ParkRules.text_keys():
		referenced[key] = true
		if not entries.has(key):
			_fail("The 3D park has no translation key %s" % key)
	for npc: StringName in npcs:
		var key := ContentText.npc_key(npc)
		referenced[key] = true
		if not entries.has(key):
			_fail("Resident %s has no name key %s" % [npc, key])

func _check_code_references() -> void:
	var pattern := RegEx.create_from_string("\"((?:%s)_[A-Z0-9_]+)\"" % "|".join(PREFIXES))
	var plural_ids := {}
	for key: String in entries:
		if not entries[key].plural.is_empty():
			plural_ids[entries[key].plural] = true
	for root in SCAN_ROOTS:
		for path in _files(root):
			var text := FileAccess.get_file_as_string(path)
			for match in pattern.search_all(text):
				var key := match.get_string(1)
				referenced[key] = true
				if not entries.has(key) and not plural_ids.has(key):
					_fail("%s references %s, which translations.csv lacks" % [path, key])

func _report_unused() -> void:
	for key: String in entries:
		if referenced.has(key) or not entries[key].plural.is_empty() and referenced.has(entries[key].plural):
			continue
		if DYNAMIC_PREFIXES.any(func(prefix: String) -> bool: return key.begins_with(prefix)):
			continue
		unused.append(key)

static func _files(root: String) -> PackedStringArray:
	var found := PackedStringArray()
	var directory := DirAccess.open(root)
	if directory == null:
		return found
	for name in directory.get_files():
		if name.get_extension() in ["gd", "tscn", "tres"]:
			found.append(root.path_join(name))
	for name in directory.get_directories():
		found.append_array(_files(root.path_join(name)))
	return found
