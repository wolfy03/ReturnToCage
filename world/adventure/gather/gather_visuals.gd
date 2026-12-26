extends Node2D
## Optional presentation for a region's GatherPoints. No loot or input logic.
## Each scene has a removable Harvest child and optional persistent scenery.
@export var scenes_by_item: Dictionary[StringName, String] = {}

func _ready() -> void:
	# The region creates its interaction targets during its own _ready().
	get_parent().ready.connect(_attach_visuals, CONNECT_ONE_SHOT)

func _attach_visuals() -> void:
	var region := get_parent()
	if region.server_runtime_mode:
		return
	var targets: Dictionary[StringName, InteractionTarget] = {}
	for child in region.get_children():
		if child is InteractionTarget and child.is_in_group(&"world_gather"):
			targets[child.interaction_id] = child
	for point in get_children():
		if not point is FieldGatherPoint or not point.enabled or not scenes_by_item.has(point.item_id):
			continue
		var target := targets.get(point.interaction_id) as InteractionTarget
		var path := scenes_by_item[point.item_id]
		var packed := load(path) as PackedScene
		if packed == null:
			continue
		var scenery := packed.instantiate()
		var harvest := scenery.get_node_or_null("Harvest") as Node2D
		if harvest == null:
			push_warning("Gather visual missing Harvest: " + path)
			scenery.free()
			continue
		if point.item_id == &"tree_bark" and scenery.has_node("Oak"):
			# The editor uses the same 540 px bands. No gameplay RNG or save data.
			var variant := posmod(floori(point.position.x / 540.0), 4)
			if variant > 0:
				var oak := scenery.get_node("Oak") as Sprite2D
				oak.texture = load("res://assets/decorations/forest/gather/oak_%d.png" % (variant + 1))
		point.add_child(scenery)
		# The existing target is freed on local success or remote consumption.
		if target == null:
			# Returning to a harvested tree keeps its trunk and collision aligned.
			harvest.free()
			continue
		harvest.reparent(target)
		for visual in target.get_children():
			if visual is Polygon2D:
				visual.hide()
