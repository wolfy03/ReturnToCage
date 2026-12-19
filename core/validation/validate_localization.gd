extends Node
## Translation table and usage checks; tools/check_project.py runs this scene.

func _ready() -> void:
	var audit := LocalizationAudit.new()
	var passed := audit.run()
	# Unused keys are reported, never removed: code may compose them.
	for key in audit.unused:
		print("LOCALIZATION UNUSED KEY %s" % key)
	if passed:
		print("LOCALIZATION VALIDATION PASS (%d keys, locales %s, %d unused)" % [
			audit.entries.size(), ", ".join(audit.locales), audit.unused.size()])
		get_tree().quit(0)
		return
	for error in audit.errors:
		push_error(error)
	print("LOCALIZATION VALIDATION FAIL (%d errors)" % audit.errors.size())
	get_tree().quit(1)
