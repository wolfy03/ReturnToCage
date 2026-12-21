extends Control
## Read-only preview of the constellation screen (P8) with sample ranks: First
## Breath 1, Wingbeat 1, Plumage 0 and one point left. Nothing here touches a
## session; it is for looking at the layout in both languages and sizes.

var view: ConstellationView
var progression := PersonalProgressionState.new(&"preview")
var service := PerkService.new(ContentRegistry)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	progression.achievements = AchievementState.new(&"preview")
	for id in [&"first_collection", &"safe_return"]:
		progression.achievements.unlock(id, 1_800_000_000, false, AchievementState.Cause.LIVE_EVENT)
	progression.perks.restore({&"perk_first_breath": 1, &"perk_wingbeat": 1} as Dictionary[StringName, int])
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.05, 0.05, 0.04, 1.0)
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view = ConstellationView.new()
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.anchor_left = 0.06
	view.anchor_right = 0.94
	view.anchor_top = 0.06
	view.anchor_bottom = 0.94
	view.configure(ContentRegistry.get_definition(&"constellation_homebird") as ConstellationDefinition,
		func(perk_id: StringName) -> PerkQuote: return service.quote(progression, perk_id),
		func() -> Dictionary: return service.points(progression), &"preview")
