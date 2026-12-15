class_name NetworkEntityRegistry
extends Node
## Network identities of one world scene's entities: enemies, loot and death
## drops. Every world scene (and every host ServerWorldRuntime, which
## instantiates its own scene) owns one registry, so the world boundary is the
## registry instance itself: two worlds may both use entity 1 independently,
## while inside one scene every entity has a distinct ID. The managers keep
## their world ID for RPC routing and receive-side validation; the registry
## itself knows nothing about worlds. It only holds references: the entities
## are scene children and live and die with the scene.

const MAX_ENTITY_ID := 2147483647
# Pickup intents carry a numeric ID. A loot ID is never reused, in another
# world or a recreated runtime either, so an old intent can never claim a new
# item; this counter is process-wide while lookups stay per registry.
static var _next_loot_id := 1

var _next_entity_id := 1
var _entities: Dictionary[int, Node] = {}

func entity_count() -> int:
	return _entities.size()

## Issues the next ID of this registry (authority side).
func register_entity(node: Node) -> int:
	return _register_next_entity(node, 1)

## Like register_entity(), but never below any loot ID issued in this process.
func register_loot_entity(node: Node) -> int:
	var id := _register_next_entity(node, _next_loot_id)
	if id > 0:
		_next_loot_id = id + 1
	return id

func _register_next_entity(node: Node, minimum_id: int) -> int:
	if node == null or _next_entity_id <= 0:
		return 0
	var entity_id := maxi(_next_entity_id, minimum_id)
	# An issued ID never replaces an entity already registered under it.
	while _entities.has(entity_id) and entity_id <= MAX_ENTITY_ID:
		entity_id += 1
	if entity_id > MAX_ENTITY_ID:
		return 0
	_next_entity_id = entity_id + 1
	_entities[entity_id] = node
	return entity_id

## Records an ID the authority issued (receiving side). A taken ID is refused.
func register_remote_entity(entity_id: int, node: Node) -> bool:
	if entity_id <= 0 or node == null or _entities.has(entity_id):
		return false
	_entities[entity_id] = node
	return true

func unregister_entity(entity_id: int) -> void:
	_entities.erase(entity_id)

func get_entity(entity_id: int) -> Node:
	if not _entities.has(entity_id):
		return null
	var entity: Node = _entities[entity_id]
	if not is_instance_valid(entity):
		_entities.erase(entity_id)
		return null
	return entity

func has_entity(entity_id: int) -> bool:
	return get_entity(entity_id) != null
