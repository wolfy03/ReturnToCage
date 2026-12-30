class_name ParkRules
extends RefCounted
## Static tables of the 3D park. Items are the project's own ItemDefinitions;
## runtime amounts live only in [ParkState].

const WOOD := &"tree_bark"
const STONE := &"clean_pebble"
const MOSS := &"moss_fiber"
const BERRY := &"berry"
const SCRAP := &"rusty_scrap"
const ITEMS: Array[StringName] = [WOOD, STONE, MOSS, BERRY, SCRAP]
const MAX_ITEM := 999
## The field art of items whose definition has no icon.
const PICTURES := {
	STONE: "res://assets/decorations/forest/gather/pebble_pile.png",
	MOSS: "res://assets/decorations/forest/gather/moss_fiber.png",
	BERRY: "res://assets/decorations/forest/gather/berry_bush.png",
	SCRAP: "res://assets/decorations/sewer/gather/rusty_scrap.png",
}

## strikes: presses needed. bonus_tool doubles the yield, needs_tool gates it.
const NODES := {
	&"twig": {"item": WOOD, "amount": 2, "strikes": 2, "respawn": 90.0, "bonus_tool": &"axe"},
	&"pebble": {"item": STONE, "amount": 2, "strikes": 1, "respawn": 110.0},
	&"moss": {"item": MOSS, "amount": 2, "strikes": 1, "respawn": 100.0},
	&"berry": {"item": BERRY, "amount": 3, "strikes": 1, "respawn": 120.0},
	&"scrap": {"item": SCRAP, "amount": 1, "strikes": 3, "respawn": 240.0, "needs_tool": &"pick"},
}
const TOOLS := {
	&"axe": {WOOD: 3, STONE: 2, MOSS: 1},
	&"pick": {WOOD: 3, STONE: 3, MOSS: 2},
	&"glider": {WOOD: 4, MOSS: 5},
}
## snap: "cell" fills a 4x4 grid cell, "edge" stands on a cell side, "free" stands anywhere.
const PIECES := {
	&"floor": {"cost": {WOOD: 3}, "snap": "cell"},
	&"wall": {"cost": {WOOD: 3}, "snap": "edge"},
	&"window": {"cost": {WOOD: 3, STONE: 1}, "snap": "edge"},
	&"door": {"cost": {WOOD: 3}, "snap": "edge"},
	&"ramp": {"cost": {WOOD: 4, MOSS: 1}, "snap": "cell"},
	&"roof": {"cost": {WOOD: 2, MOSS: 3}, "snap": "cell"},
	&"fence": {"cost": {WOOD: 2}, "snap": "edge"},
	&"lantern": {"cost": {WOOD: 1, SCRAP: 1, BERRY: 1}, "snap": "free"},
	&"bed": {"cost": {WOOD: 2, MOSS: 4}, "snap": "free"},
}
const CELL := 4.0
const LEVEL := 3.0
const MAX_STRUCTURES := 600
const BASE_STAMINA := 100.0
const ACORNS_PER_UPGRADE := 3
const STAMINA_PER_UPGRADE := 12.0

## goal kinds: deliver (items are handed over), tool, pieces, reach, glide, acorns.
## Goals are combined; after names the quests that must be done first.
const QUESTS := {
	&"wood": {"npc": &"hazel", "goal": {"deliver": {WOOD: 6}}, "reward": {STONE: 4, MOSS: 3}},
	&"axe": {"npc": &"hazel", "after": [&"wood"], "goal": {"tool": &"axe"}, "reward": {WOOD: 10}},
	&"shelter": {"npc": &"hazel", "after": [&"axe"], "goal": {"pieces": {&"floor": 1, &"wall": 2, &"roof": 1}}, "reward": {MOSS: 8}},
	&"berries": {"npc": &"barley", "goal": {"deliver": {BERRY: 9}}, "reward": {WOOD: 8, STONE: 4}},
	&"summit": {"npc": &"chestnut", "goal": {"reach": &"summit"}, "reward": {WOOD: 4, MOSS: 5}},
	&"flight": {"npc": &"chestnut", "after": [&"summit"], "goal": {"tool": &"glider", "glide": 50}, "reward": {BERRY: 6, SCRAP: 1}},
	&"scrap": {"npc": &"pinecone", "goal": {"deliver": {SCRAP: 3}}, "reward": {MOSS: 10, STONE: 6}},
	&"home": {"npc": &"hazel", "after": [&"shelter", &"flight"], "goal": {"pieces": {&"bed": 1, &"lantern": 1}, "acorns": 9}, "reward": {BERRY: 12}},
}
const NPCS := {
	&"hazel": {"model": "squirrel", "at": Vector2(9, 10)},
	&"chestnut": {"model": "chipmunk", "at": Vector2(-37, 31)},
	&"barley": {"model": "mouse", "at": Vector2(25, -20)},
	&"pinecone": {"model": "hedgehog", "at": Vector2(-47, -44)},
}

static func item_name(id: StringName) -> String:
	return ContentText.display_name(ContentRegistry.get_definition(id))

static func item_icon(id: StringName) -> Texture2D:
	var icon := (ContentRegistry.get_definition(id) as ItemDefinition).icon
	return icon if icon != null else load(PICTURES[id]) as Texture2D

static func text(kind: String, id: StringName, suffix: String = "") -> String:
	return LocalizationManager.text("PARK_%s_%s%s" % [kind, String(id).to_upper(), suffix])

## Every composed key above, so the localization audit can require them.
static func text_keys() -> PackedStringArray:
	var keys := PackedStringArray()
	var tables := {"TOOL": [TOOLS, ["", "_DESC"]], "PIECE": [PIECES, [""]], "NPC": [NPCS, ["", "_IDLE"]],
			"QUEST": [QUESTS, ["_TITLE", "_OFFER", "_WAIT", "_DONE"]], "MARK": [{&"summit": true}, [""]]}
	for kind: String in tables:
		for id: StringName in tables[kind][0]:
			for suffix: String in tables[kind][1]:
				keys.append("PARK_%s_%s%s" % [kind, String(id).to_upper(), suffix])
	return keys

static func cost_text(cost: Dictionary) -> String:
	var parts := PackedStringArray()
	for id: StringName in cost:
		parts.append("%s %d" % [item_name(id), cost[id]])
	return " · ".join(parts)
