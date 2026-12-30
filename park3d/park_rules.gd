class_name ParkRules
extends RefCounted
## Static park tables. Runtime amounts live in ParkState.

const WOOD := &"tree_bark"
const STONE := &"clean_pebble"
const MOSS := &"moss_fiber"
const BERRY := &"berry"
const SCRAP := &"rusty_scrap"
const ITEMS: Array[StringName] = [WOOD, STONE, MOSS, BERRY, SCRAP]
const MAX_ITEM := 999
const PICTURES := {
	WOOD: preload("res://assets/park3d/icons/loose_bark.png"),
	STONE: preload("res://assets/park3d/icons/pebble_pile.png"),
	MOSS: preload("res://assets/park3d/icons/moss_fiber.png"),
	BERRY: preload("res://assets/park3d/icons/berry_bush.png"),
	SCRAP: preload("res://assets/park3d/icons/rusty_scrap.png"),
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
	&"spear": {WOOD: 4, SCRAP: 1, MOSS: 1},
	&"sling": {WOOD: 2, MOSS: 3, STONE: 3},
}

const HEALTH := 100.0
const MEAL := 25.0              ## one berry
## Attack steps in seconds. A blow lands only while a step is active; the next
## step may start from `chain` on. reach and arc (degrees) are measured from the
## hero's chest. shot: the step throws instead of swinging.
const WEAPONS := {
	&"sword": [
		{"clip": "attack_1", "startup": 0.15, "active": 0.10, "recovery": 0.25, "chain": 0.30, "damage": 8.0, "reach": 1.9, "arc": 150.0, "push": 4.0, "cost": 4.0},
		{"clip": "attack_2", "startup": 0.15, "active": 0.10, "recovery": 0.25, "chain": 0.30, "damage": 8.0, "reach": 1.9, "arc": 150.0, "push": 4.0, "cost": 4.0},
		{"clip": "attack_3", "startup": 0.23, "active": 0.10, "recovery": 0.37, "chain": 9.0, "damage": 14.0, "reach": 2.1, "arc": 110.0, "push": 8.0, "cost": 7.0},
	],
	&"spear": [
		{"clip": "thrust", "startup": 0.17, "active": 0.10, "recovery": 0.28, "chain": 0.36, "damage": 11.0, "reach": 2.9, "arc": 50.0, "push": 6.0, "cost": 6.0},
		{"clip": "attack_2", "startup": 0.18, "active": 0.12, "recovery": 0.35, "chain": 9.0, "damage": 11.0, "reach": 2.7, "arc": 170.0, "push": 9.0, "cost": 8.0},
	],
	&"sling": [
		{"clip": "throw", "startup": 0.18, "active": 0.05, "recovery": 0.32, "chain": 9.0, "damage": 8.0, "shot": 27.0, "push": 3.0, "cost": 8.0},
	],
}
## Rolling: untouchable for the first `safe` seconds.
const ROLL := {"seconds": 0.46, "safe": 0.27, "speed": 11.0, "cost": 20.0}

## Combat stats, attack timings in seconds and drops for each species.
const FOES := {
	&"sewer_rat": {"max_health": 30.0, "attack_damage": 8.0, "style": "bite", "speed": 5.0, "notice": 13.0, "range": 2.3, "windup": 0.50, "strike": 0.20, "rest": 0.85, "rush": 9.0, "size": 0.55, "loot": {SCRAP: 1, WOOD: 1}},
	&"sewer_beetle": {"max_health": 24.0, "attack_damage": 7.0, "style": "charge", "speed": 3.2, "notice": 12.0, "range": 7.0, "windup": 0.80, "strike": 0.75, "rest": 1.40, "rush": 12.5, "size": 0.65, "loot": {STONE: 2}},
	&"frog": {"max_health": 18.0, "attack_damage": 6.0, "style": "leap", "speed": 4.6, "notice": 12.0, "range": 6.0, "windup": 0.60, "strike": 0.70, "rest": 1.20, "rush": 8.0, "size": 0.65, "loot": {MOSS: 2}},
	&"cave_spider": {"max_health": 20.0, "attack_damage": 8.0, "style": "web", "speed": 3.8, "notice": 15.0, "range": 10.0, "windup": 0.70, "strike": 0.15, "rest": 1.90, "rush": 13.0, "size": 0.60, "loot": {MOSS: 1, SCRAP: 1}},
	&"caterpillar": {"max_health": 16.0, "attack_damage": 4.0, "style": "bite", "speed": 1.5, "notice": 7.0, "range": 1.9, "windup": 0.70, "strike": 0.18, "rest": 1.50, "rush": 4.0, "size": 0.55, "loot": {BERRY: 2}},
	&"pigeon_diver": {"max_health": 20.0, "attack_damage": 9.0, "style": "dive", "speed": 6.5, "notice": 18.0, "range": 11.0, "windup": 0.75, "strike": 1.10, "rest": 2.00, "rush": 15.0, "size": 0.70, "loot": {WOOD: 2, BERRY: 1}},
}
const FOE_RESPAWN := 180.0
const WEB_SECONDS := 2.5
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

## goal kinds: deliver (items are handed over), tool, pieces, reach, glide,
## acorns, defeat.
## Goals are combined; after names the quests that must be done first.
const QUESTS := {
	&"wood": {"npc": &"hazel", "goal": {"deliver": {WOOD: 6}}, "reward": {STONE: 4, MOSS: 3}},
	&"axe": {"npc": &"hazel", "after": [&"wood"], "goal": {"tool": &"axe"}, "reward": {WOOD: 10}},
	&"shelter": {"npc": &"hazel", "after": [&"axe"], "goal": {"pieces": {&"floor": 1, &"wall": 2, &"roof": 1}}, "reward": {MOSS: 8}},
	&"berries": {"npc": &"barley", "goal": {"deliver": {BERRY: 9}}, "reward": {WOOD: 8, STONE: 4}},
	&"summit": {"npc": &"chestnut", "goal": {"reach": &"summit"}, "reward": {WOOD: 4, MOSS: 5}},
	&"flight": {"npc": &"chestnut", "after": [&"summit"], "goal": {"tool": &"glider", "glide": 50}, "reward": {BERRY: 6, SCRAP: 1}},
	&"scrap": {"npc": &"pinecone", "goal": {"deliver": {SCRAP: 3}}, "reward": {MOSS: 10, STONE: 6}},
	&"pests": {"npc": &"barley", "after": [&"berries"], "goal": {"defeat": {&"caterpillar": 2, &"sewer_beetle": 2}}, "reward": {SCRAP: 2, MOSS: 4}},
	&"webs": {"npc": &"pinecone", "after": [&"scrap"], "goal": {"defeat": {&"cave_spider": 2}}, "reward": {STONE: 8, SCRAP: 2}},
	&"raiders": {"npc": &"chestnut", "after": [&"flight"], "goal": {"defeat": {&"sewer_rat": 3, &"pigeon_diver": 1}}, "reward": {WOOD: 10, BERRY: 6}},
	&"home": {"npc": &"hazel", "after": [&"shelter", &"flight"], "goal": {"pieces": {&"bed": 1, &"lantern": 1}, "acorns": 9}, "reward": {BERRY: 12}},
}
const NPCS := {
	&"hazel": {"model": "squirrel", "at": Vector2(9, 10)},
	&"chestnut": {"model": "chipmunk", "at": Vector2(-37, 31)},
	&"barley": {"model": "mouse", "at": Vector2(25, -20)},
	&"pinecone": {"model": "hedgehog", "at": Vector2(-47, -44)},
}

static func foe_name(kind: StringName) -> String:
	return LocalizationManager.text("ENEMY_%s_NAME" % String(kind).to_upper())

static func item_name(id: StringName) -> String:
	return LocalizationManager.text("ITEM_%s_NAME" % String(id).to_upper())

static func item_icon(id: StringName) -> Texture2D:
	return PICTURES[id]

static func text(kind: String, id: StringName, suffix: String = "") -> String:
	return LocalizationManager.text("PARK_%s_%s%s" % [kind, String(id).to_upper(), suffix])

## Every composed key above, so the localization audit can require them.
static func text_keys() -> PackedStringArray:
	var keys := PackedStringArray()
	var tables := {"WEAPON": [WEAPONS, [""]], "TOOL": [TOOLS, ["", "_DESC"]], "PIECE": [PIECES, [""]], "NPC": [NPCS, ["", "_IDLE"]],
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
