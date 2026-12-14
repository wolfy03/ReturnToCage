extends Node
## Wrote tests/fixtures/step6_1_saves/*.json. It ran inside a checkout of
## a2ccb63 (STEP 6.1, the last build without shipped achievements), so those
## files are what that build really saved, not what this one thinks it saved:
##
##   git worktree add --detach <dir> a2ccb63
##   copy this script and its scene to <dir>/tests/fixtures/
##   godot --headless --path <dir> --editor --quit
##   godot --headless --path <dir> res://tests/fixtures/write_step6_1_saves.tscn -- <output directory>
##
## Every state is made by that build's own commands and events. Only the local
## player's ID is replaced afterwards, by the placeholder the test swaps back.

const F := preload("res://tests/fixtures/quest_achievement_fixtures.gd")
const T := QuestObjectiveDefinition.ObjectiveType
const MILO := &"milo"
const OTHER := &"player_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const PLACEHOLDER := "player_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

var _directory := ""

func _ready() -> void:
	_directory = OS.get_cmdline_user_args()[0]
	_run.call_deferred()

func _run() -> void:
	NetworkManager.leave_game()
	for name in ["not_accepted", "in_progress", "goals_met", "claimed", "archived_repeat"]:
		GameSession.start_new_game()
		call("_" + name)
		_write(name)
	print("STEP 6.1 SAVES WRITTEN definitions=", ContentRegistry.all_definitions().size())
	get_tree().quit()

func _not_accepted() -> void:
	pass

func _in_progress() -> void:
	GameSession.start_quest(&"sewer_supplies")
	GameSession.report_quest_event(T.COLLECT_ITEM, &"rusty_scrap", 2)

func _goals_met() -> void:
	_in_progress()
	GameSession.report_quest_event(T.COLLECT_ITEM, &"rusty_scrap", 2)
	GameSession.settlement.storage.add_item(&"rusty_scrap", 3)
	GameSession.upgrade_facility(&"workbench")

## A long-played world: statistics for two players and no achievement yet.
func _claimed() -> void:
	_goals_met()
	GameSession.claim_quest_reward(&"sewer_supplies")
	GameSession.report_quest_event(T.TALK_TO_NPC, MILO)
	GameSession.report_quest_event(T.COLLECT_ITEM, &"berry", 27)
	GameSession.report_quest_event(T.KILL_ENEMY, &"sewer_beetle", 5)
	GameSession.report_quest_event(T.KILL_ENEMY, &"frog", 1)
	GameSession.report_quest_event(T.SURVIVE_DURATION, &"survive_seconds", 400)
	GameSession.attach_player(42, OTHER)
	GameSession.report_quest_event(T.KILL_ENEMY, &"frog", 1, OTHER)
	GameSession.detach_player(42)

## A repeatable quest from content this build no longer ships.
func _archived_repeat() -> void:
	var gone := F.simple_quest(&"old_repeatable", QuestDefinition.Scope.PERSONAL)
	gone.repeatable = true
	gone.reward_item_ids = [&"berry"]
	gone.reward_amounts = [1]
	ContentRegistry._definitions[gone.id] = gone
	for run in 3:
		GameSession.start_quest(gone.id)
		GameSession.report_quest_event(T.COLLECT_ITEM, &"berry", 1)
		GameSession.claim_quest_reward(gone.id)
	GameSession.start_quest(&"sewer_supplies")

func _write(name: String) -> void:
	var path := "user://%s.json" % name
	if not SaveManager.save_game(path):
		push_error("cannot save " + name)
	ContentRegistry._definitions.erase(&"old_repeatable")
	var text := FileAccess.get_file_as_string(path).replace(String(GameSession.get_local_player_id()), PLACEHOLDER)
	var stream := FileAccess.open(_directory.path_join(name + ".json"), FileAccess.WRITE)
	stream.store_string(text + "\n")
	stream.close()
