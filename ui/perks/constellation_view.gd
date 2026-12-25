class_name ConstellationView
extends PanelContainer
## The constellation screen's content (P8): the map on the left (about 70%),
## the selected star's details on the right, the constellation name and the
## point balance on top. Read-only: it shows what its providers report and
## never changes ranks or points. Selecting and moving between stars costs
## nothing. The purchase button and its confirmation are P9's.
##
## Providers: reader(perk_id) -> PerkQuote, and points() -> {total, spent,
## available}. The owner key remembers each player's last selection; the first
## opening selects the constellation's root star.

signal selection_changed(perk_id: StringName)

const MAP_RATIO := 7.0
const DETAIL_RATIO := 3.0

## owner key -> last selected perk (runtime only).
static var _last_selection: Dictionary[StringName, StringName] = {}

var constellation: ConstellationDefinition
var selected: StringName = &""
var map: ConstellationMap
var title_label: Label
var tabs := HBoxContainer.new()
var points_label: Label
var name_label: Label
var description_label: Label
var rank_label: Label
var now_label: Label
var next_label: Label
var cost_label: Label
var status_label: Label
## The box the P9 window puts its action buttons in.
var actions: HBoxContainer
var _reader: Callable
var _points: Callable
var _owner_key: StringName = &""

func _init() -> void:
	theme = ItemUIStyle.make_theme()
	_build()

func _build() -> void:
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	header.add_child(tabs)
	title_label = _label(header, 26, false)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	points_label = _label(header, 20, false)
	points_label.add_theme_color_override("font_color", ConstellationStar.GOLD)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	content.add_child(body)
	map = ConstellationMap.new()
	map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map.size_flags_stretch_ratio = MAP_RATIO
	map.custom_minimum_size = Vector2(360, 300)
	map.star_pressed.connect(select)
	body.add_child(map)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.size_flags_stretch_ratio = DETAIL_RATIO
	details.add_theme_constant_override("separation", 8)
	body.add_child(details)
	name_label = _label(details, 22)
	description_label = _label(details, 16)
	rank_label = _label(details, 16)
	now_label = _label(details, 16)
	next_label = _label(details, 16)
	cost_label = _label(details, 16)
	status_label = _label(details, 16)
	status_label.add_theme_color_override("font_color", ItemUIStyle.ACCENT)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.add_child(spacer)
	actions = HBoxContainer.new()
	details.add_child(actions)

## Header labels stay on one line; detail labels wrap inside the panel.
func _label(parent: Control, font_size: int, wrap: bool = true) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wrap else TextServer.AUTOWRAP_OFF
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.add_theme_font_size_override("font_size", font_size)
	label.custom_minimum_size = Vector2(0, 0)
	parent.add_child(label)
	return label

func configure(p_constellation: ConstellationDefinition, reader: Callable, points: Callable, owner_key: StringName) -> void:
	constellation = p_constellation
	_reader = reader
	_points = points
	_owner_key = StringName("%s/%s" % [owner_key, constellation.id])
	map.configure(constellation)
	var remembered: StringName = _last_selection.get(_owner_key, &"")
	selected = remembered if constellation.star_positions.has(remembered) else root_star()
	refresh()

## The first star without prerequisites, in map order (A for Homebird).
func root_star() -> StringName:
	for perk_id in constellation.perk_ids():
		var perk := ContentRegistry.get_definition(perk_id) as PerkDefinition
		if perk != null and perk.prerequisites.is_empty():
			return perk_id
	return constellation.perk_ids()[0] if not constellation.perk_ids().is_empty() else &""

func select(perk_id: StringName) -> void:
	if constellation == null or not constellation.star_positions.has(perk_id):
		return
	selected = perk_id
	_last_selection[_owner_key] = perk_id
	refresh()
	selection_changed.emit(perk_id)

func focus_selected() -> void:
	var star: ConstellationStar = map.stars.get(selected)
	if star != null:
		star.grab_focus()

func quote(perk_id: StringName) -> PerkQuote:
	return _reader.call(perk_id) if _reader.is_valid() else PerkQuote.new()

func refresh() -> void:
	if constellation == null:
		return
	title_label.text = ContentText.display_name(constellation)
	var points: Dictionary = _points.call() if _points.is_valid() else {}
	points_label.text = LocalizationManager.text("UI_PERK_POINTS", {"available": points.get("available", 0), "total": points.get("total", 0)})
	for perk_id in map.stars:
		var q := quote(perk_id)
		map.stars[perk_id].show_state(look_of(q), q.current_rank, maxi(1, q.max_rank), perk_id == selected)
		map.stars[perk_id].tooltip_text = ContentText.display_name(ContentRegistry.get_definition(perk_id))
	map.update_edges(func(perk_id: StringName) -> int: return quote(perk_id).current_rank)
	_show_details()
	_last_selection[_owner_key] = selected

static func look_of(q: PerkQuote) -> ConstellationStar.Look:
	if q.current_rank >= q.max_rank and q.max_rank > 0:
		return ConstellationStar.Look.MAXED
	if q.current_rank > 0:
		return ConstellationStar.Look.INVESTED_AVAILABLE if q.code == PerkQuote.Code.OK else ConstellationStar.Look.INVESTED
	return ConstellationStar.Look.AVAILABLE if q.code == PerkQuote.Code.OK else ConstellationStar.Look.LOCKED

func _show_details() -> void:
	var perk := ContentRegistry.get_definition(selected) as PerkDefinition
	if perk == null:
		return
	var q := quote(selected)
	name_label.text = ContentText.display_name(perk)
	description_label.text = ContentText.description(perk)
	rank_label.text = LocalizationManager.text("UI_PERK_RANK", {"rank": q.current_rank, "max": perk.max_rank})
	now_label.text = LocalizationManager.text("UI_PERK_NOW", {"effect": effect_text(perk, q.current_rank)})
	if q.current_rank < perk.max_rank:
		next_label.text = LocalizationManager.text("UI_PERK_NEXT", {"effect": effect_text(perk, q.current_rank + 1)})
		cost_label.text = LocalizationManager.text("UI_PERK_COST", {"cost": perk.cost_of_rank(q.current_rank + 1)})
	else:
		next_label.text = LocalizationManager.text("UI_PERK_MAX")
		cost_label.text = ""
	cost_label.visible = not cost_label.text.is_empty()
	status_label.text = status_text(q)

## What the selected star's next rank needs, or that it can be invested.
static func status_text(q: PerkQuote) -> String:
	match q.code:
		PerkQuote.Code.OK:
			return LocalizationManager.text("UI_PERK_AVAILABLE")
		PerkQuote.Code.MAX_RANK:
			return "" # The next-rank line already says it is the maximum.
		PerkQuote.Code.NO_POINTS:
			return LocalizationManager.text("UI_PERK_NO_POINTS")
		PerkQuote.Code.PREREQUISITE:
			var lines: Array[String] = []
			for gap in q.unmet:
				lines.append(LocalizationManager.text("UI_PERK_NEEDS", {
					"name": ContentText.display_name(ContentRegistry.get_definition(gap.perk_id)),
					"rank": gap.required_rank, "current": gap.current_rank}))
			return "\n".join(lines)
	return ""

## The effects a perk gives at `rank` (nothing at rank 0).
static func effect_text(perk: PerkDefinition, rank: int) -> String:
	if rank <= 0:
		return LocalizationManager.text("UI_PERK_NOTHING")
	var parts: Array[String] = []
	for effect in perk.effects:
		var amount := _number(effect.amount_per_rank * rank)
		match effect.kind:
			PerkEffect.Kind.BOW_AIM:
				parts.append(LocalizationManager.text("UI_PERK_EFFECT_BOW_AIM"))
			PerkEffect.Kind.BOW_DAMAGE:
				parts.append(LocalizationManager.text("UI_PERK_EFFECT_BOW_DAMAGE", {"amount": amount}))
			PerkEffect.Kind.BOW_COST:
				parts.append(LocalizationManager.text("UI_PERK_EFFECT_BOW_COST", {"amount": amount}))
			PerkEffect.Kind.BOW_IMPACT:
				parts.append(LocalizationManager.text("UI_PERK_EFFECT_BOW_IMPACT", {"amount": amount}))
			PerkEffect.Kind.SPEAR_DAMAGE:
				parts.append(LocalizationManager.text("UI_PERK_EFFECT_SPEAR_DAMAGE", {"amount": amount}))
			PerkEffect.Kind.SPEAR_COST:
				parts.append(LocalizationManager.text("UI_PERK_EFFECT_SPEAR_COST", {"amount": amount}))
			PerkEffect.Kind.SPEAR_IMPACT:
				parts.append(LocalizationManager.text("UI_PERK_EFFECT_SPEAR_IMPACT", {"amount": amount}))
			PerkEffect.Kind.STAT_ADD:
				parts.append(LocalizationManager.text("UI_PERK_EFFECT_STAT", {"stat": String(TranslationServer.translate("STAT_" + String(effect.stat_id).to_upper())), "amount": amount}))
			PerkEffect.Kind.UNLOCK_SKILL:
				parts.append(LocalizationManager.text("UI_PERK_EFFECT_UNLOCK", {"skill": ContentText.display_name(ContentRegistry.get_definition(effect.skill_id))}))
			PerkEffect.Kind.SKILL_COST_REDUCTION:
				parts.append(LocalizationManager.text("UI_PERK_EFFECT_COST", {"skill": ContentText.display_name(ContentRegistry.get_definition(effect.skill_id)), "amount": amount}))
	return ", ".join(parts)

static func _number(value: float) -> String:
	return str(int(value)) if is_equal_approx(value, roundf(value)) else "%.1f" % value

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and constellation != null:
		refresh()
