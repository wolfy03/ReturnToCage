class_name SkillSlotBar
extends Control
## The two fixed skill slots on the HUD (S6). Display only: it reads the bound
## player's PlayerState, the stamina mirror and GameSession.resolve_skill_access()
## and changes nothing. Remaining seconds shown here are a reading of the model,
## never a timer of its own.
##
## A line is rewritten only when its visible text changes. A refusal shows a short
## translated reason; a success shows a separate confirmation, so the two never
## look alike.

const SLOTS: Array[int] = [1, 2]
const FEEDBACK_SECONDS := 1.6
const REFUSED_COLOR := Color(1.0, 0.55, 0.5)
const USED_COLOR := Color(0.6, 1.0, 0.6)
## The bar sits over bright scenery; an outline keeps it readable everywhere.
const OUTLINE_COLOR := Color(0.0, 0.0, 0.0, 0.85)
const OUTLINE_SIZE := 5

## Language-independent states, for tests and later UI.
const STATE_NONE := &"none"
const STATE_LOCKED := &"locked"
const STATE_READY := &"ready"
const STATE_ACTIVE := &"active"
const STATE_COOLDOWN := &"cooldown"
const STATE_NO_STAMINA := &"no_stamina"

var bound_actor: PlayerActor
const ICONS := {
	&"skill_sprint": preload("res://ui/hud/sprint.svg"),
	&"skill_guard": preload("res://ui/hud/guard.svg"),
}

var _titles: Dictionary[int, Label] = {}
var _icons: Dictionary[int, TextureRect] = {}
var _slot_labels: Dictionary[int, Label] = {}
var _cards: Dictionary[int, PanelContainer] = {}
var _last_text: Dictionary[int, String] = {}
var _feedback_label: Label
var _feedback_remaining: float = 0.0
## "used" or "refused" while feedback is shown, else "".
var feedback_kind: StringName = &""
var _binding_generation: int = 0
## How many times a slot line was rewritten; tests use it to prove the
## update-on-change rule.
var text_writes: int = 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(432, 62)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	add_child(row)
	row.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for slot in SLOTS:
		var card := PanelContainer.new()
		card.name = "Slot%d" % slot
		card.add_theme_stylebox_override("panel", ItemUIStyle.box(Color("121e1e"), Color("756d50")))
		card.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(card)
		_cards[slot] = card
		var content := VBoxContainer.new()
		content.alignment = BoxContainer.ALIGNMENT_CENTER
		content.add_theme_constant_override("separation", 0)
		card.add_child(content)
		var heading := HBoxContainer.new()
		heading.add_theme_constant_override("separation", 6)
		content.add_child(heading)
		var key := Label.new()
		key.text = str(slot)
		key.add_theme_stylebox_override("normal", ItemUIStyle.box(Color("e5c68b"), Color("ffebbd")))
		key.add_theme_color_override("font_color", Color("162322"))
		key.size_flags_vertical = SIZE_SHRINK_CENTER
		heading.add_child(key)
		var icon := TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(32, 32)
		heading.add_child(icon)
		_icons[slot] = icon
		_titles[slot] = _label(heading, 16)
		_slot_labels[slot] = _label(content, 13)
	_feedback_label = Label.new()
	_feedback_label.name = "Feedback"
	_feedback_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feedback_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_outline(_feedback_label)
	add_child(_feedback_label)
	_feedback_label.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
	_feedback_label.offset_top = -40
	_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	refresh()

func _label(parent: Control, font_size: int) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.clip_text = true
	parent.add_child(label)
	return label

func _exit_tree() -> void:
	bind(null)

func _outline(label: Label) -> void:
	label.add_theme_constant_override("outline_size", OUTLINE_SIZE)
	label.add_theme_color_override("font_outline_color", OUTLINE_COLOR)

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_feedback_label.text = ""
		feedback_kind = &""
		refresh()

## Binds the local presentation actor (or null). Events of a previously bound
## actor are ignored from here on.
func bind(actor: PlayerActor) -> void:
	_binding_generation += 1
	if is_instance_valid(bound_actor) and bound_actor.network_skill != null \
			and bound_actor.network_skill.skill_request_resolved.is_connected(_on_skill_request_resolved):
		bound_actor.network_skill.skill_request_resolved.disconnect(_on_skill_request_resolved)
	bound_actor = actor if is_instance_valid(actor) and actor.presentation_enabled else null
	_feedback_remaining = 0.0
	feedback_kind = &""
	if _feedback_label != null:
		_feedback_label.text = ""
	if bound_actor != null and bound_actor.network_skill != null:
		bound_actor.network_skill.skill_request_resolved.connect(_on_skill_request_resolved)
	refresh()

func _process(delta: float) -> void:
	if _feedback_remaining > 0.0:
		_feedback_remaining -= delta
		if _feedback_remaining <= 0.0:
			_feedback_label.text = ""
			feedback_kind = &""
	refresh()

## Recomputes both lines and writes only those whose text changed.
func refresh() -> void:
	if _slot_labels.is_empty():
		return
	for slot in SLOTS:
		var view := _view(slot)
		var text := _slot_text(slot, view)
		if _last_text.get(slot) == text:
			continue
		_last_text[slot] = text
		_cards[slot].visible = not view.is_empty()
		if view.is_empty():
			continue
		_cards[slot].tooltip_text = text + "\n" + ContentText.description(view.skill)
		_titles[slot].text = ContentText.display_name(view.skill)
		_icons[slot].texture = ICONS.get(view.skill.id)
		_icons[slot].modulate = Color("888888") if view.state == STATE_LOCKED else Color.WHITE
		var label := _slot_labels[slot]
		var cost := LocalizationManager.text("HUD_COST", {"cost": "%.0f" % view.cost})
		label.text = _status(view) if view.state == STATE_ACTIVE else "%s  ·  %s" % [_status(view), cost]
		var color := ItemUIStyle.MUTED
		match view.state:
			STATE_ACTIVE, STATE_READY: color = Color("90e4b6")
			STATE_COOLDOWN: color = ItemUIStyle.ACCENT
			STATE_NO_STAMINA: color = REFUSED_COLOR
		label.add_theme_color_override("font_color", color)
		text_writes += 1

func slot_state(slot: int) -> StringName:
	var view := _view(slot)
	return view.get("state", STATE_NONE)

## Whole seconds shown for [effect, cooldown]; 0 when not shown.
func slot_seconds(slot: int) -> Array[int]:
	var view := _view(slot)
	return [int(view.get("active", 0)), int(view.get("cooldown", 0))]

func slot_text(slot: int) -> String:
	return _slot_text(slot, _view(slot))

func _slot_text(slot: int, view: Dictionary) -> String:
	if view.is_empty():
		return ""
	return LocalizationManager.text("HUD_SKILL_SLOT", {
		"key": slot, "name": ContentText.display_name(view.skill), "cost": "%.0f" % view.cost, "status": _status(view),
	})

func _status(view: Dictionary) -> String:
	var status: String
	match view.state:
		STATE_LOCKED:
			status = LocalizationManager.text("HUD_SKILL_LOCKED")
		STATE_ACTIVE:
			status = LocalizationManager.text("HUD_SKILL_ACTIVE_COOLDOWN", {"active": view.active, "cooldown": view.cooldown}) \
				if view.cooldown > 0 else LocalizationManager.text("HUD_SKILL_ACTIVE", {"active": view.active})
		STATE_COOLDOWN:
			status = LocalizationManager.text("HUD_SKILL_COOLDOWN", {"cooldown": view.cooldown})
		STATE_NO_STAMINA:
			status = LocalizationManager.text("HUD_SKILL_NO_STAMINA")
		_:
			status = LocalizationManager.text("HUD_SKILL_READY")
	return status

func _view(slot: int) -> Dictionary:
	if not is_instance_valid(bound_actor):
		return {}
	var skill := ContentRegistry.get_skill_by_slot(slot)
	var state := GameSession.get_player(bound_actor.peer_id)
	var player_id := GameSession.get_player_id(bound_actor.peer_id)
	if skill == null or state == null or player_id.is_empty():
		return {}
	var granted: bool
	var cost: float
	# A client shows its owner state from the host; the host and offline read the
	# authoritative answer. Between host corrections a client counts down for
	# display only.
	var elapsed := 0.0
	if NetworkManager.is_authoritative_simulation():
		var access := GameSession.resolve_skill_access(player_id, skill.id)
		granted = access.granted
		cost = access.stamina_cost
	else:
		var service := get_tree().get_first_node_in_group(&"player_skill_replication_service") as PlayerSkillReplicationService \
			if is_inside_tree() else null
		var mirrored := service.mirrored_slot(slot) if service != null else null
		if mirrored == null:
			return {}
		granted = mirrored.granted
		cost = mirrored.stamina_cost
		if state.skill_mirror_received_msec >= 0:
			elapsed = maxf(0.0, (Time.get_ticks_msec() - state.skill_mirror_received_msec) / 1000.0)
	var view := {"skill": skill, "cost": cost, "active": 0, "cooldown": 0}
	view.cooldown = int(ceilf(maxf(0.0, state.skills.remaining(skill.id) - elapsed)))
	var effect: ActiveEffect = state.effects.active_effects.get(
		StringName("%s/%s" % [SkillCooldownSaveCodec.effect_source(skill.id), skill.effect_id]))
	if effect != null:
		view.active = int(ceilf(maxf(0.0, effect.remaining - elapsed)))
	if not granted:
		view.state = STATE_LOCKED
	elif view.active > 0:
		view.state = STATE_ACTIVE
	elif view.cooldown > 0:
		view.state = STATE_COOLDOWN
	elif GameSession.get_player_stamina(bound_actor.peer_id) < cost:
		view.state = STATE_NO_STAMINA
	else:
		view.state = STATE_READY
	return view

func _on_skill_request_resolved(result: SkillUseResult) -> void:
	if result == null or not is_instance_valid(bound_actor):
		return
	var skill := ContentRegistry.get_definition(result.skill_id) as SkillDefinition
	var skill_name := ContentText.display_name(skill) if skill != null else ""
	if result.success:
		feedback_kind = &"used"
		_feedback_label.text = LocalizationManager.text("HUD_SKILL_USED", {"name": skill_name})
		_feedback_label.add_theme_color_override("font_color", USED_COLOR)
	else:
		feedback_kind = &"refused"
		_feedback_label.text = refusal_text(result.code)
		_feedback_label.add_theme_color_override("font_color", REFUSED_COLOR)
	_feedback_remaining = FEEDBACK_SECONDS
	refresh()

static func refusal_text(code: SkillUseResult.Code) -> String:
	match code:
		SkillUseResult.Code.LOCKED:
			return LocalizationManager.text("HUD_SKILL_REFUSED_LOCKED")
		SkillUseResult.Code.COOLDOWN:
			return LocalizationManager.text("HUD_SKILL_REFUSED_COOLDOWN")
		SkillUseResult.Code.NO_STAMINA:
			return LocalizationManager.text("HUD_SKILL_REFUSED_NO_STAMINA")
		SkillUseResult.Code.BUSY:
			return LocalizationManager.text("HUD_SKILL_REFUSED_BUSY")
	return LocalizationManager.text("HUD_SKILL_REFUSED_UNAVAILABLE")
