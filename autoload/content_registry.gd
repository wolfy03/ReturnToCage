extends Node

signal registry_reloaded(errors: PackedStringArray)

const CONTENT_ROOT := "res://data/content"
const REQUIRED_START_ID: StringName = &"default_game_start"
var _definitions: Dictionary[StringName, ContentDefinition] = {}
var _definition_paths: Dictionary[StringName, String] = {}
var _load_errors := PackedStringArray()

func _ready() -> void:
	var errors := reload_all()
	print("[CONTENT] Registered %d definitions from %s (%s)" % [
		_definitions.size(), CONTENT_ROOT, "editor" if OS.has_feature("editor") else "export"])
	for error in errors:
		push_error("[CONTENT] %s" % error)

func reload_all() -> PackedStringArray:
	_definitions.clear()
	_definition_paths.clear()
	_load_errors.clear()
	_scan_directory(CONTENT_ROOT)
	var errors := validate_all()
	registry_reloaded.emit(errors)
	return errors

func _scan_directory(path: String) -> void:
	# Export remaps .tres to binary resources. ResourceLoader enumerates logical
	# resource names in both editor filesystems and exported packs.
	var entries := ResourceLoader.list_directory(path)
	entries.sort()
	if entries.is_empty():
		_load_errors.append("content directory empty or unavailable: %s; check Export resource filters" % path)
		return
	for entry in entries:
		var full_path := path.path_join(entry)
		if entry.ends_with("/"):
			_scan_directory(full_path)
		elif entry.get_extension().to_lower() in ["tres", "res"]:
			_register_resource(full_path, ResourceLoader.load(full_path))

func _register_resource(path: String, resource: Resource) -> void:
	if resource == null:
		_load_errors.append("cannot load content resource: %s" % path)
	elif not resource is ContentDefinition:
		_load_errors.append("invalid content resource type (expected ContentDefinition): %s" % path)
	elif resource.id.is_empty():
		_load_errors.append("empty content id: %s" % path)
	elif _definitions.has(resource.id):
		_load_errors.append("duplicate content id %s: %s (first registered from %s)" % [
			resource.id, path, _definition_paths.get(resource.id, "unknown")])
	else:
		_definitions[resource.id] = resource
		_definition_paths[resource.id] = path

func get_definition(id: StringName) -> ContentDefinition:
	return _definitions.get(id)

func get_item(id: StringName) -> ItemDefinition:
	return _definitions.get(id) as ItemDefinition

func get_skill_by_slot(slot: int) -> SkillDefinition:
	if not SkillDefinition.SLOT_STATS.has(slot):
		return null
	var skill: SkillDefinition
	for definition in _definitions.values():
		if definition is SkillDefinition and definition.slot == slot:
			if skill != null:
				return null
			skill = definition
	return skill

func has_id(id: StringName) -> bool:
	return _definitions.has(id)

func all_definitions() -> Array[ContentDefinition]:
	var result: Array[ContentDefinition] = []
	for definition in _definitions.values():
		result.append(definition)
	return result

func validate_all() -> PackedStringArray:
	var errors := _load_errors.duplicate()
	if not get_definition(REQUIRED_START_ID) is GameStartDefinition:
		errors.append("Missing or invalid GameStartDefinition: %s under %s" % [REQUIRED_START_ID, CONTENT_ROOT])
	if not get_definition(&"normal") is DifficultyDefinition:
		errors.append("Missing or invalid DifficultyDefinition: normal under %s" % CONTENT_ROOT)
	for definition in _definitions.values():
		errors.append_array(definition.validate_definition(self))
	errors.append_array(_validate_set(all_definitions()))
	return errors

## Validates candidates as if they were registered: each candidate is checked
## against the registered content with every candidate laid over it, so
## candidates added together may reference each other. The registry itself is
## never changed, whether the batch passes or fails.
##
## A candidate whose id is already registered replaces that definition. It must
## be the same definition class: an id that changes kind (an item id becoming a
## quest) is refused and named. A same-class replacement can still break
## registered content that reads it, so every registered definition outside
## the batch is validated again against the combined view.
func validate_batch(resources: Array[ContentDefinition]) -> PackedStringArray:
	var errors := PackedStringArray()
	var seen: Dictionary[StringName, bool] = {}
	var replaced: Array[StringName] = []
	for definition in resources:
		if definition.id.is_empty():
			errors.append("empty content id in batch")
			continue
		if seen.has(definition.id):
			errors.append("duplicate content id in batch: %s" % definition.id)
			continue
		seen[definition.id] = true
		var existing := get_definition(definition.id)
		if existing == null or existing == definition:
			continue
		replaced.append(definition.id)
		if existing.get_script() != definition.get_script():
			errors.append("content id %s would replace a registered %s with a %s" % [
				definition.id, _definition_kind(existing), _definition_kind(definition)])
	var context := ContentOverlayRegistry.new(self, resources)
	for definition in resources:
		errors.append_array(definition.validate_definition(context))
	if not replaced.is_empty():
		var replaced_ids := ", ".join(replaced.map(func(id: StringName) -> String: return String(id)))
		for definition in all_definitions():
			if seen.has(definition.id):
				continue
			for error in definition.validate_definition(context):
				errors.append("registered %s breaks when the batch replaces %s: %s" % [definition.id, replaced_ids, error])
	errors.append_array(_validate_set(context.all_definitions()))
	context.free()
	return errors

static func _validate_set(definitions: Array[ContentDefinition]) -> PackedStringArray:
	var errors := QuestAchievementGraphValidator.validate(definitions)
	errors.append_array(PerkGraphValidator.validate(definitions, perk_budget_limit()))
	if definitions.any(func(definition: ContentDefinition) -> bool: return definition is PerkDefinition):
		errors.append_array(PerkPointPolicy.validate(definitions))
	var slots: Dictionary[int, StringName] = {}
	for definition in definitions:
		if not definition is SkillDefinition:
			continue
		var slot: int = definition.slot
		if not SkillDefinition.SLOT_STATS.has(slot):
			errors.append("%s: invalid skill slot %d" % [definition.id, slot])
		elif slots.has(slot):
			errors.append("duplicate skill slot %d: %s and %s" % [slot, slots[slot], definition.id])
		else:
			slots[slot] = definition.id
	for slot: int in SkillDefinition.SLOT_STATS:
		if not slots.has(slot):
			errors.append("missing required skill slot %d" % slot)
	return errors

## The largest number of perk points a player can ever hold (PerkPointPolicy).
static func perk_budget_limit() -> int:
	return PerkPointPolicy.max_points()

static func _definition_kind(definition: ContentDefinition) -> String:
	var script := definition.get_script() as Script
	var kind := script.get_global_name() if script != null else &""
	return String(kind) if not kind.is_empty() else definition.get_class()
