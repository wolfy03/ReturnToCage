class_name WorldLabels
extends Control
## Drawn over the world: foe health, damage numbers and the names of friends.

var world: GameWorld
var _numbers: Array[Dictionary] = []     ## {at, text, color, age}
var _shown: Dictionary[int, float] = {}  ## foe index -> seconds its bar stays

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func number(at: Vector3, text: String, color: Color) -> void:
	_numbers.append({"at": at, "text": text, "color": color, "age": 0.0})

func struck(index: int) -> void:
	_shown[index] = 5.0

func _process(delta: float) -> void:
	for entry in _numbers:
		entry.age += delta
		entry.at += Vector3.UP * delta * 1.1
	_numbers = _numbers.filter(func(entry: Dictionary) -> bool: return entry.age < 0.9)
	for index: int in _shown.keys():
		_shown[index] -= delta
		if _shown[index] <= 0.0 or not world.wilds.foes[index].is_alive():
			_shown.erase(index)
	queue_redraw()

func _text(at: Vector2, text: String, size_px: int, color: Color) -> void:
	var font := get_theme_default_font()
	var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	at.x -= wide * 0.5
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, 7, Color(0.12, 0.07, 0.04, 0.9 * color.a))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, color)

func _draw() -> void:
	var lens := world.camera.lens
	for index in _shown:
		var foe := world.wilds.foes[index]
		var over := foe.global_position + Vector3.UP * 1.75
		if lens.is_position_behind(over):
			continue
		var at := lens.unproject_position(over)
		draw_rect(Rect2(at - Vector2(34, 4), Vector2(68, 9)), Color(0.12, 0.07, 0.04, 0.8))
		draw_rect(Rect2(at - Vector2(32, 2), Vector2(64 * foe.health / foe.max_health, 5)), Color("e2583c"))
	for hero: PlayerBody in world.heroes.values():
		var over := hero.global_position + Vector3.UP * 1.45
		if hero == world.hero or lens.is_position_behind(over) or lens.global_position.distance_to(over) > 60.0:
			continue
		var at := lens.unproject_position(over)
		_text(at, LocalizationManager.text("GAME_PLAYER", {"number": hero.slot + 1}), 16, Color("fff3d6"))
		draw_rect(Rect2(at + Vector2(-26, 5), Vector2(52, 6)), Color(0.12, 0.07, 0.04, 0.7))
		draw_rect(Rect2(at + Vector2(-25, 6), Vector2(50 * hero.fight.health / GameRules.HEALTH, 4)), Color("7fb04a"))
	for entry in _numbers:
		if not lens.is_position_behind(entry.at):
			_text(lens.unproject_position(entry.at), entry.text, 24, Color(entry.color, 1.0 - smoothstep(0.5, 0.9, entry.age)))
