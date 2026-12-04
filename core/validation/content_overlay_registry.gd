class_name ContentOverlayRegistry
extends Node
## Read-only registry view: a base registry (normally ContentRegistry) with
## candidate definitions laid over it. Answers the same lookups validators and
## domain services use, so batch candidates can reference each other and tests
## can add fixture content without writing into ContentRegistry. The base is
## never modified. Not added to the tree: the owner calls free().

var _base: Node
var _overlay: Dictionary[StringName, ContentDefinition] = {}

func _init(base: Node = null, candidates: Array[ContentDefinition] = []) -> void:
	_base = base
	for definition in candidates:
		add(definition)

func add(definition: ContentDefinition) -> void:
	if definition != null and not definition.id.is_empty():
		_overlay[definition.id] = definition

func get_definition(id: StringName) -> ContentDefinition:
	if _overlay.has(id):
		return _overlay[id]
	return _base.get_definition(id) if _base != null else null

func get_item(id: StringName) -> ItemDefinition:
	return get_definition(id) as ItemDefinition

func has_id(id: StringName) -> bool:
	return get_definition(id) != null

func all_definitions() -> Array[ContentDefinition]:
	var result: Array[ContentDefinition] = []
	if _base != null:
		for definition: ContentDefinition in _base.all_definitions():
			if not _overlay.has(definition.id):
				result.append(definition)
	result.append_array(_overlay.values())
	return result
