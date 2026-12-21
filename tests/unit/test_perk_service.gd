extends RefCounted
## P3: perk points and the one-rank purchase rule on detached models. Points come
## from the start and the policy's unlocked achievements; nothing is stored but
## the ranks, and a refused purchase changes nothing.

const Code := PerkQuote.Code
const A := &"perk_first_breath"
const B := &"perk_wingbeat"
const C := &"perk_plumage"
const D := &"perk_light_step"
const E := &"perk_guard"
const F := &"perk_deep_breath"

var _service := PerkService.new(ContentRegistry)

func run(t: Node) -> void:
	_test_points(t)
	_test_first_path(t)
	_test_duplicates_and_stale(t)
	_test_refusals(t)
	_test_players_independent(t)
	_test_budget_revision(t)
	_test_policy(t)

func _player(id: StringName, unlocked: Array[StringName]) -> PersonalProgressionState:
	var progression := PersonalProgressionState.new(id)
	if not unlocked.is_empty():
		progression.achievements = AchievementState.new(id)
		for achievement_id in unlocked:
			progression.achievements.unlock(achievement_id, 1_800_000_000, false, AchievementState.Cause.LIVE_EVENT)
	return progression

func _buy(progression: PersonalProgressionState, perk_id: StringName) -> PerkQuote:
	return _service.try_rank_up(progression, perk_id, progression.perks.rank(perk_id), progression.perks.revision)

func _test_points(t: Node) -> void:
	t.assert_equal(_service.points(_player(&"p", [])), {"total": 1, "spent": 0, "available": 1}, "no achievement record: the start point only")
	var two := _player(&"p", [&"first_collection", &"safe_return", &"first_upgrade"])
	t.assert_equal(_service.points(two).total, 3, "two policy achievements add 2; others add nothing")
	var all := _player(&"p", PerkPointPolicy.ACHIEVEMENT_IDS)
	t.assert_equal(_service.points(all).total, PerkPointPolicy.max_points(), "every policy achievement gives the maximum")
	t.assert_equal(PerkPointPolicy.max_points(), 6, "the maximum is 6")
	t.assert_equal(ContentRegistry.perk_budget_limit(), 6, "content validation uses the same maximum")

func _test_first_path(t: Node) -> void:
	var player := _player(&"p", [&"first_collection", &"safe_return"])
	for perk_id in [A, C, E]:
		var bought := _buy(player, perk_id)
		t.assert_true(bought.success and bought.code == Code.OK and bought.current_rank == 1, "%s is bought" % perk_id)
	t.assert_equal(_service.points(player), {"total": 3, "spent": 3, "available": 0}, "A, C and E use all 3 points")
	var f := _service.quote(player, F)
	t.assert_equal([f.code, f.unmet], [Code.PREREQUISITE, [{"perk_id": B, "current_rank": 0, "required_rank": 1}]],
		"F is refused: B 0 of 1 (C 1 is met)")
	var b := _service.quote(player, B)
	t.assert_equal([b.code, b.next_rank, b.next_cost, b.available_points], [Code.NO_POINTS, 1, 1, 0], "B needs a point that is not there")

func _test_duplicates_and_stale(t: Node) -> void:
	var player := _player(&"p", [&"first_collection", &"safe_return", &"first_hunt"])
	_buy(player, A)
	var revision := player.perks.revision
	var first := _service.try_rank_up(player, B, 0, revision)
	var again := _service.try_rank_up(player, B, 0, revision)
	t.assert_true(first.success and not again.success, "the same request twice raises B once")
	t.assert_equal([again.code, player.perks.rank(B)], [Code.STALE_RANK, 1], "the repeat is stale, B stays 1")
	var old_revision := _service.try_rank_up(player, B, 1, revision)
	t.assert_equal([old_revision.code, player.perks.rank(B)], [Code.STALE_REVISION, 1], "a request from an older screen does not buy B 2")
	var b2 := _service.try_rank_up(player, B, 1, player.perks.revision)
	t.assert_true(b2.success and player.perks.rank(B) == 2, "the current request buys B 2")
	t.assert_equal(_service.quote(player, D).code, Code.OK, "with B 2 the fourth point opens D")
	t.assert_true(_buy(player, D).success and _service.points(player).available == 0, "A, B 2 and D spend all 4 points")

func _test_refusals(t: Node) -> void:
	var player := _player(&"p", [&"first_collection"])
	_buy(player, A)
	_buy(player, B)
	var before := [player.perks.ranks(), player.perks.revision]
	var signals := [0]
	var count := func(_revision: int) -> void: signals[0] += 1
	player.perks.changed.connect(count)
	t.assert_equal(_buy(player, A).code, Code.MAX_RANK, "A is at its max rank")
	t.assert_equal(_buy(player, C).code, Code.NO_POINTS, "no point left for C")
	t.assert_equal(_buy(player, D).code, Code.PREREQUISITE, "D needs B 2")
	t.assert_equal(_service.try_rank_up(player, &"perk_missing", 0, player.perks.revision).code, Code.UNKNOWN_PERK, "an unknown perk")
	t.assert_equal(_service.try_rank_up(player, &"skill_sprint", 0, player.perks.revision).code, Code.UNKNOWN_PERK, "a skill is not a perk")
	t.assert_equal([player.perks.ranks(), player.perks.revision, signals[0]], [before[0], before[1], 0], "refusals change nothing and announce nothing")
	player.perks.changed.disconnect(count)
	var quote := _service.quote(player, D)
	t.assert_equal([quote.current_rank, quote.max_rank, quote.next_rank, quote.next_cost, quote.unmet],
		[0, 1, 1, 1, [{"perk_id": B, "current_rank": 1, "required_rank": 2}]], "a quote names the next rank, its cost and the gap")
	t.assert_equal(_service.quote(player, D).revision, player.perks.revision, "quoting changes nothing")

func _test_players_independent(t: Node) -> void:
	var a := _player(&"player_a", [&"first_collection", &"safe_return"])
	var b := _player(&"player_b", [])
	_buy(a, A)
	_buy(a, C)
	t.assert_equal([_service.points(a).available, _service.points(b).available], [1, 1], "each player spends their own points")
	t.assert_equal([b.perks.rank(A), b.perks.revision], [0, 0], "B's ranks and revision are untouched by A")
	t.assert_true(_buy(b, A).success and _buy(b, B).code == Code.NO_POINTS, "B buys A with its own single point")
	t.assert_equal(a.perks.rank(C), 1, "A keeps its ranks")

func _test_budget_revision(t: Node) -> void:
	var player := _player(&"p", [&"first_collection"])
	t.assert_true(not _service.refresh_budget(player), "the first sighting records the budget silently")
	var revision := player.perks.revision
	player.achievements.unlock(&"first_hunt", 1_800_000_100, true, AchievementState.Cause.LIVE_EVENT)
	t.assert_true(_service.refresh_budget(player) and player.perks.revision == revision + 1, "a new policy achievement announces one revision")
	t.assert_true(not _service.refresh_budget(player), "the same budget announces nothing again")
	t.assert_true(not player.achievements.unlock(&"first_hunt", 1_800_000_200, true, AchievementState.Cause.REEVALUATION), "a re-evaluation unlocks nothing new")
	player.achievements.commit_reward_claim(&"first_hunt")
	t.assert_true(not _service.refresh_budget(player), "a reward claim pays no extra point")
	player.achievements.unlock(&"first_upgrade", 1_800_000_300, false, AchievementState.Cause.LIVE_EVENT)
	t.assert_true(not _service.refresh_budget(player), "an achievement outside the policy changes no budget")
	t.assert_equal([_service.points(player).total, player.perks.revision], [3, revision + 1], "3 points, one revision step")
	var stale := _service.try_rank_up(player, A, 0, revision)
	t.assert_equal(stale.code, Code.STALE_REVISION, "a purchase seen before the budget change is stale")

func _test_policy(t: Node) -> void:
	var definitions := ContentRegistry.all_definitions()
	t.assert_equal(PerkPointPolicy.validate(definitions), PackedStringArray(), "the shipped policy names five achievements")
	var duplicate: Array[StringName] = [&"first_hunt", &"first_hunt"]
	t.assert_true(Array(PerkPointPolicy.validate(definitions, duplicate)).any(func(e: String) -> bool: return e.contains("duplicate")), "a duplicate ID is refused")
	var missing: Array[StringName] = [&"first_missing"]
	t.assert_true(Array(PerkPointPolicy.validate(definitions, missing)).any(func(e: String) -> bool: return e.contains("not an AchievementDefinition")), "an unknown ID is refused")
	var not_achievement: Array[StringName] = [&"skill_sprint"]
	t.assert_true(not PerkPointPolicy.validate(definitions, not_achievement).is_empty(), "a non-achievement ID is refused")
	t.assert_true(not PerkPointPolicy.validate(definitions, PerkPointPolicy.ACHIEVEMENT_IDS, -1).is_empty(), "a negative start is refused")
