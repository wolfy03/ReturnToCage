class_name SkillSlotBar
extends Control
## Keys are editable shortcuts. Costs, access and timers always belong to
## the selected skill, including on a client reading the server mirror.

signal layout_changed

class ShortcutDrag:
	var owner: SkillHotbar
	var id: StringName

const SLOTS := SkillHotbar.KEYS
const BAR_SIZE := Vector2(492, 110)
const FEEDBACK_SECONDS := 1.6
const REFUSED_COLOR := Color(1.0, 0.55, 0.5)
const USED_COLOR := Color(0.6, 1.0, 0.6)
## The bar sits over bright scenery; an outline keeps it readable everywhere.
const OUTLINE_COLOR := Color(0.0, 0.0, 0.0, 0.85)
const OUTLINE_SIZE := 5

## Language-independent states, for tests and later UI.
const STATE_NONE := &"none"
const STATE_DEPLETED := &"depleted"
const STATE_LOCKED := &"locked"
const STATE_READY := &"ready"
const STATE_ACTIVE := &"active"
const STATE_COOLDOWN := &"cooldown"
const STATE_NO_MANA := &"no_mana"
const STATE_NO_STAMINA := &"no_stamina"

const ICONS := {
	&"skill_heal": preload("res://ui/hud/heal.svg"),
	&"skill_fireball": preload("res://ui/hud/fireball.svg"),
	&"skill_sprint": preload("res://ui/hud/sprint.svg"),
	&"skill_guard": preload("res://ui/hud/guard.svg"),
}

var inventory_window: InventoryWindow
var bound_actor: PlayerActor
var editing := false
var cards: Dictionary[int, SkillSlot] = {}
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
	custom_minimum_size = BAR_SIZE
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	add_child(grid)
	grid.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for key in SLOTS:
		var card := SkillSlot.new(key)
		grid.add_child(card)
		cards[key] = card
		card.set_drag_forwarding(_drag_slot.bind(key), _can_drop, _drop.bind(key))
		card.gui_input.connect(_slot_input.bind(key))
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

func set_editing(value: bool) -> void:
	editing = value
	for card in cards.values():
		card.set_editing(value)
	if not editing and get_viewport().gui_get_drag_data() is ShortcutDrag:
		get_viewport().gui_cancel_drag()

func _layout() -> SkillHotbar:
	var state := bound_actor.player_state() if is_instance_valid(bound_actor) else null
	return state.hotbar if state != null else null

func _drag_slot(_at: Vector2, key: int) -> Variant:
	var layout := _layout()
	if not editing or layout == null:
		return null
	return drag_entry(_at, cards[key], layout.entry_at(key))

func drag_entry(_at: Vector2, source: Control, entry: ContentDefinition) -> Variant:
	var layout := _layout()
	if not editing or layout == null or entry == null:
		return null
	var preview := TextureRect.new()
	preview.texture = ItemSlotView.icon_for(entry) if entry is ItemDefinition else ICONS.get(entry.id)
	preview.modulate.a = 0.88
	preview.mouse_filter = MOUSE_FILTER_IGNORE
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.size = Vector2(40, 40)
	source.set_drag_preview(preview)
	var drag := ShortcutDrag.new()
	drag.owner = layout
	drag.id = entry.id
	return drag

func _drop_id(data: Variant) -> StringName:
	var layout := _layout()
	if not editing or layout == null:
		return &""
	if data is ShortcutDrag and data.owner == layout:
		return data.id
	if data is InventoryWindow.SlotDrag and is_instance_valid(inventory_window):
		var item := inventory_window.dragged_consumable(data, bound_actor.player_state())
		if item != null:
			return item.id
	return &""

func _can_drop(_at: Vector2, data: Variant) -> bool:
	return not _drop_id(data).is_empty()

func _drop(_at: Vector2, data: Variant, key: int) -> void:
	var id := _drop_id(data)
	if not id.is_empty():
		_assign(key, id)

func _slot_input(event: InputEvent, key: int) -> void:
	if editing and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		cards[key].accept_event()
		_assign(key, &"")

func _assign(key: int, id: StringName) -> void:
	var layout := _layout()
	if layout == null or not layout.assign(key, id):
		return
	if not NetworkManager.is_authoritative_simulation():
		layout.client_preferences(GameSession.get_local_player_id(), GameSession.session_id, true)
	refresh()
	layout_changed.emit()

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

## Empty slots stay visible as drop targets.
func refresh() -> void:
	if cards.is_empty():
		return
	for slot in SLOTS:
		var view := _view(slot)
		var text := _slot_text(slot, view)
		if _last_text.get(slot) == text:
			continue
		_last_text[slot] = text
		text_writes += 1
		if view.is_empty():
			cards[slot].display("", null, "", Color.WHITE, false, "")
			continue
		if view.has("item"):
			var depleted: bool = view.state == STATE_DEPLETED
			cards[slot].display(ContentText.display_name(view.item), ItemSlotView.icon_for(view.item),
					"×%d" % view.quantity, REFUSED_COLOR if depleted else ItemUIStyle.ACCENT,
					depleted, text + "\n" + ContentText.description(view.item))
			continue
		var color := ItemUIStyle.MUTED
		var status := _status(view)
		match view.state:
			STATE_ACTIVE:
				color = Color("90e4b6")
				status = LocalizationManager.text("HUD_SKILL_TIMERS", {"active": view.active, "cooldown": view.cooldown})
			STATE_READY:
				color = Color("90e4b6")
				if view.skill.mana_cost > 0:
					color = Color("7fceff")
					status = LocalizationManager.text("HUD_MAGIC_READY", {"cost": "%.0f" % view.cost})
				else:
					status += " · %.0f" % view.cost
			STATE_COOLDOWN:
				color = ItemUIStyle.ACCENT
			STATE_NO_STAMINA, STATE_NO_MANA:
				color = REFUSED_COLOR
		cards[slot].display(ContentText.display_name(view.skill), ICONS.get(view.skill.id),
				status, color, view.state == STATE_LOCKED, text + "\n" + ContentText.description(view.skill))

func refresh_keys() -> void:
	for slot: int in cards:
		cards[slot].set_key(KeyBindings.caption(LocalInputContext.SKILL_ACTIONS[slot - 1]))
	refresh()

func slot_state(slot: int) -> StringName:
	var view := _view(slot)
	return view.get("state", STATE_NONE)

## Whole seconds shown for [effect, cooldown]; 0 when not shown.
func slot_seconds(slot: int) -> Array[int]:
	var view := _view(slot)
	return [int(view.get("active", 0)), int(view.get("cooldown", 0))]

func slot_text(slot: int) -> String:
	return _slot_text(slot, _view(slot))

func catalog_text(skill: SkillDefinition) -> String:
	var layout := _layout()
	if layout == null or skill == null:
		return ""
	return _slot_text(layout.key_for(skill.id), _skill_view(skill))

func _slot_text(slot: int, view: Dictionary) -> String:
	if view.is_empty():
		return ""
	if view.has("item"):
		return LocalizationManager.text("HUD_HOTBAR_ITEM", {
			"key": KeyBindings.caption(LocalInputContext.SKILL_ACTIONS[slot - 1]), "name": ContentText.display_name(view.item), "quantity": view.quantity,
		})
	return LocalizationManager.text("HUD_MAGIC_SLOT" if view.skill.mana_cost > 0 else "HUD_SKILL_SLOT", {
		"key": KeyBindings.caption(LocalInputContext.SKILL_ACTIONS[slot - 1]) if slot > 0 else LocalizationManager.text("HUD_SKILL_UNBOUND"),
		"name": ContentText.display_name(view.skill), "cost": "%.0f" % view.cost, "status": _status(view),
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
		STATE_NO_MANA:
			status = LocalizationManager.text("HUD_SKILL_NO_MANA")
		STATE_NO_STAMINA:
			status = LocalizationManager.text("HUD_SKILL_NO_STAMINA")
		_:
			status = LocalizationManager.text("HUD_SKILL_READY")
	return status

func _view(slot: int) -> Dictionary:
	var layout := _layout()
	if layout == null:
		return {}
	var entry := layout.entry_at(slot)
	if entry is ItemDefinition:
		var quantity := bound_actor.player_state().inventory.count(entry.id)
		return {"item": entry, "quantity": quantity, "state": STATE_READY if quantity > 0 else STATE_DEPLETED}
	return _skill_view(entry) if entry is SkillDefinition else {}

func _skill_view(skill: SkillDefinition) -> Dictionary:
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
		var mirrored := service.mirrored_slot(skill.slot) if service != null else null
		if mirrored == null:
			return {}
		granted = mirrored.granted
		cost = mirrored.stamina_cost
		if state.skill_mirror_received_msec >= 0:
			elapsed = maxf(0.0, (Time.get_ticks_msec() - state.skill_mirror_received_msec) / 1000.0)
	if skill.mana_cost > 0:
		cost = skill.mana_cost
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
	elif state.mana < skill.mana_cost:
		view.state = STATE_NO_MANA
	elif skill.mana_cost == 0 and GameSession.get_player_stamina(bound_actor.peer_id) < cost:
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
		SkillUseResult.Code.HEALTH_FULL:
			return LocalizationManager.text("INVENTORY_HEALTH_FULL")
		SkillUseResult.Code.NO_MANA:
			return LocalizationManager.text("HUD_SKILL_NO_MANA")
		SkillUseResult.Code.NO_STAMINA:
			return LocalizationManager.text("HUD_SKILL_REFUSED_NO_STAMINA")
		SkillUseResult.Code.BUSY:
			return LocalizationManager.text("HUD_SKILL_REFUSED_BUSY")
	return LocalizationManager.text("HUD_SKILL_REFUSED_UNAVAILABLE")
