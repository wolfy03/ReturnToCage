class_name LanguageOptionButton
extends OptionButton
## Lists "System default" and every supported language by its own name, and
## applies a choice at once. The list is rebuilt from the registered
## translations, so a new language needs no change here.

func _ready() -> void:
	item_selected.connect(_on_item_selected)
	refresh()

## Rebuilds the entries and selects the saved preference.
func refresh() -> void:
	clear()
	var system_name := LocalizationManager.get_language_name(LocalizationManager.detect_system_language())
	add_item(LocalizationManager.text("SETTINGS_LANGUAGE_SYSTEM", {"language": system_name}))
	set_item_metadata(0, LocalizationManager.SYSTEM_LANGUAGE)
	for locale in LocalizationManager.get_supported_languages():
		var index := item_count
		# Native names are the same in every language and are never translated.
		add_item(LocalizationManager.get_language_name(locale))
		set_item_metadata(index, locale)
	var preference := LocalizationManager.get_language_preference()
	for index in item_count:
		if get_item_metadata(index) == preference:
			select(index)
			return
	select(0)

func _on_item_selected(index: int) -> void:
	LocalizationManager.set_language(String(get_item_metadata(index)))

func _notification(what: int) -> void:
	# The system entry's caption is in the current language.
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		refresh.call_deferred()
