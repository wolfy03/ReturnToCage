extends Node

signal session_reset
# Local-player UI compatibility signal. Peer-specific runtime consumers use the
# player_health_changed/player_life_changed signals below.
signal inventory_changed
# Shared, server-owned session model signals.
signal storage_changed
signal debug_map_warp_changed
signal crafting_rules_changed
signal facility_changed(facility_id: StringName, level: int)
signal resident_changed(resident_id: StringName)
signal settlement_state_changed(revision: int)
signal shared_progression_changed(revision: int)
signal quest_changed(quest_id: StringName)
signal quest_state_changed(quest_id: StringName, scope: int, owner_player_id: StringName, revision: int)
## The shipped AchievementSystem announced a newer revision for player_id
## (authority), or a client applied its owner achievement mirror.
signal achievement_state_changed(player_id: StringName, revision: int)
## A player's perk ranks or point budget changed (P3); revision is PerkState.revision.
signal perk_state_changed(player_id: StringName, revision: int)
signal player_item_state_changed(player_id: StringName, revision: int)
signal player_mana_regenerated(peer_id: int, revision: int, mana: float)
signal adventure_started(context: AdventureContext)
signal adventure_finished(result: AdventureSession.Result, summary: String)
signal difficulty_changed(id: StringName)

signal phase_changed
signal player_died(peer_id: int, result: RespawnResult)
signal player_respawned(peer_id: int, result: RespawnResult)
## A skill activation was committed (S4). Emitted once, after the cost, the
## cooldown and the effect all exist; never for a refused request.
signal player_skill_used(peer_id: int, result: SkillUseResult)
signal player_health_changed(peer_id: int, health: float, max_health: float)
signal player_life_changed(peer_id: int, life_id: int, life_phase: int)
# Emitted when a replicated combat snapshot changes a mirrored PlayerRuntimeState.
# The authoritative simulation mutates CombatRuntimeState directly and does not
# emit this per regeneration step.
signal player_combat_runtime_changed(peer_id: int, stamina: float, max_stamina: float)
signal player_registered(peer_id: int, state: PlayerState)
signal player_unregistered(peer_id: int)
signal player_world_changed(player_id: StringName, state: PlayerWorldState)
# RESPAWNING remains only for the offline scene-transition compatibility path.
enum Phase { MENU, SETTLEMENT, ADVENTURE, RESPAWNING }
var _phase: Phase = Phase.MENU
var _player_runtime: Dictionary[int, PlayerRuntimeState] = {}
var _applying_runtime_snapshot: bool = false
var phase: Phase:
	get:
		return _phase
var last_death_result: RespawnResult:
	get:
		return get_player_death_result(get_local_peer_id())

const DEFAULT_START_ID: StringName = ContentRegistry.REQUIRED_START_ID
const LOCAL_SINGLEPLAYER_PEER_ID := 1
const LOCAL_EVENT_ACTOR: StringName = &"__local_player__"

var session_id: String = ""
var play_time_seconds: float = 0.0
const DAY_SECONDS := 480.0
const START_HOUR := 10.0
var _client_visual_seconds := 0.0
# This process's own HUD status line. Writing it is a local message only.
# Authoritative code acting for a peer routes text through
# notifications.notify_player()/notify_shared() (GameplayNotificationService),
# never through this field.
var last_message: String = ""
var notifications := GameplayNotificationService.new()
var last_network_snapshot_error: String = ""
# Active peer attachment view. Canonical PlayerState ownership is keyed by the
# persistent logical player_id in _player_states_by_id.
var players: Dictionary[int, PlayerState] = {}
var _player_states_by_id: Dictionary[StringName, PlayerState] = {}
var _attached_player_ids: Dictionary[int, StringName] = {}
var _player_world_states: Dictionary[StringName, PlayerWorldState] = {}
var _adventure_sessions_by_world: Dictionary[StringName, AdventureSession] = {}
var _player_vitals_callbacks: Dictionary[int, Callable] = {}
var _player_item_callbacks: Dictionary[int, Callable] = {}
var _player_private_callbacks: Dictionary[int, Callable] = {}
var player: PlayerState:
	get:
		return get_local_player()
var settlement: SettlementState
var progression: ProgressionState = ProgressionState.new()
var adventure: AdventureState = AdventureState.new()
var difficulty: DifficultyState = DifficultyState.new()
var _quest_system: QuestSystem
## The shipped session's achievement domain (STEP 5-2). One per quest system,
## registered as a state consumer of the current dispatcher.
var _achievement_system: AchievementSystem
var gameplay_event_generation := 1
var _gameplay_events := GameplayEventDispatch.new()
enum ReturnCommit { IDLE, APPLYING, PUBLISHING }
var _return_commit := ReturnCommit.IDLE
## Survival seconds of each player on an expedition, carried between frames:
## player_id -> [world revision, seconds]. Whole seconds are reported as one
## SURVIVE_DURATION fact per batch; the fraction left when participation ends
## is dropped. Runtime only.
const SURVIVAL_BATCH_SECONDS := 10
var _survival_carry: Dictionary[StringName, Array] = {}
var _settlement_command_service: SettlementCommandService
var _player_item_command_service: PlayerItemCommandService
var _skill_service: SkillService
var _perk_service: PerkService
var _perk_committing := false

func _ready() -> void:
	achievement_state_changed.connect(_on_achievement_state_for_perks)
	perk_state_changed.connect(_on_perk_state_for_effects)
	session_reset.connect(_prime_perk_budgets)
	player_registered.connect(func(_peer_id: int, _state: PlayerState) -> void: _prime_perk_budgets())
	_create_models()
	_create_quest_system()
	var start: GameStartDefinition = get_start_definition()
	if start != null:
		_reset_states(start)

## Continuous time shared by outdoor lighting and the HUD, with midnight at zero.
func time_of_day() -> float:
	var elapsed := play_time_seconds if NetworkManager.is_authoritative_simulation() else _client_visual_seconds
	return fposmod(START_HOUR / 24.0 + elapsed / DAY_SECONDS, 1.0)

static func night_weight(time: float) -> float:
	return smoothstep(5.8, 8.0, absf(time * 24.0 - 12.0))

func is_night() -> bool:
	return night_weight(time_of_day()) >= 0.5

## Group the two halves of a night around midnight into one encounter.
func night_index() -> int:
	return floori(play_time_seconds / DAY_SECONDS + START_HOUR / 24.0 + 0.5)

func _process(delta: float) -> void:
	if not NetworkManager.is_authoritative_simulation():
		_client_visual_seconds += delta
		return
	if not session_id.is_empty():
		play_time_seconds += delta
		if phase in [Phase.SETTLEMENT, Phase.ADVENTURE]:
			for peer_id in players:
				var runtime := get_player_runtime(peer_id)
				var state: PlayerState = players[peer_id]
				# Effects, cooldowns and mana share one gate, evaluated once per
				# player per frame, and advance by the same delta. The pause flag
				# is checked here because only EffectRuntimeModel.tick() reads it.
				if runtime != null and runtime.life_phase == PlayerRuntimeState.LifePhase.ALIVE \
						and not state.effects.paused:
					if state.regenerate_mana(delta):
						player_mana_regenerated.emit(peer_id, state.item_state_revision, state.mana)
					state.effects.tick(delta)
					state.skills.tick(delta)
		_accumulate_survival(delta)
	for active_world_session in _adventure_sessions_by_world.values():
		(active_world_session as AdventureSession).elapsed_seconds += delta
	# Offline compatibility sessions predate the per-world registry.
	if not NetworkManager.is_multiplayer_active() and adventure.active_session != null:
		adventure.active_session.elapsed_seconds += delta

func _create_models() -> void:
	if not has_player(get_local_peer_id()):
		_add_player_state(get_local_peer_id(), get_player_id(get_local_peer_id()), _create_player_state())
	if settlement == null:
		settlement = SettlementState.new(
			Callable(ContentRegistry, "get_item"),
			Callable(self, "can_mutate_authoritative_state")
		)
	progression.set_mutation_guard(Callable(self, "can_mutate_authoritative_state"))
	_connect_model_signals()

func _create_quest_system() -> void:
	if _quest_system != null and _quest_system.quest_mutated.is_connected(_on_quest_mutated):
		_quest_system.quest_mutated.disconnect(_on_quest_mutated)
	# Extended quest rules (STEP 5-2): start policy, reports, expected runs, run
	# history, unlock rewards and AUTO starts. Save v6 holds everything they can
	# produce and protocol v21 replicates it (QuestStateSnapshot, owner-only
	# AchievementStateSnapshot).
	_quest_system = QuestSystem.new(progression, settlement, ContentRegistry, Callable(self, "get_player_state_by_player_id"), true)
	_quest_system.quest_mutated.connect(_on_quest_mutated)
	_quest_system.history_completed.connect(report_gameplay_event)
	_install_achievement_system()
	_settlement_command_service = SettlementCommandService.new(
		settlement,
		progression,
		ContentRegistry,
		Callable(self, "report_gameplay_events"),
		Callable(self, "publish_after_gameplay_events")
	)
	_player_item_command_service = PlayerItemCommandService.new(ContentRegistry)

## Registers this generation's AchievementSystem with the current dispatcher.
## Setup is not a gameplay command: it registers directly (Host Saved Game
## installs a session while HOSTING_RESTORING has no gameplay authority), and a
## previous instance still registered with the same dispatcher is removed so a
## fact is never counted twice.
func _install_achievement_system() -> void:
	if _achievement_system != null:
		_gameplay_events.unregister_state_consumer(Callable(_achievement_system, "apply_gameplay_event"))
		# An announcement the old instance still has queued must not reach this
		# generation's subscribers.
		_achievement_system.retire()
	_achievement_system = AchievementSystem.new(progression, ContentRegistry, Callable(self, "get_player_state_by_player_id"))
	# The id, not the object: a captured reference would cycle through the
	# system's own signal and leak it.
	var system_id := _achievement_system.get_instance_id()
	_achievement_system.achievement_state_changed.connect(func(player_id: StringName, revision: int) -> void:
		if _achievement_system != null and _achievement_system.get_instance_id() == system_id:
			achievement_state_changed.emit(player_id, revision))
	_gameplay_events.register_state_consumer(
		Callable(_achievement_system, "apply_gameplay_event"), Callable(_achievement_system, "publish_changes"))

func get_achievement_system() -> AchievementSystem:
	return _achievement_system

## The evaluation point for achievements that were added after a save was written
## (STEP 6.2): a validated save has just replaced the session. Every saved
## player's recorded statistics are compared once with the current definitions.
## An unlock found here is REEVALUATION: no event, no signal, no toast, and a
## reward waits as PENDING. Players without recorded statistics (Save v1-v5) are
## skipped; possessions never stand in for events nobody recorded. Staging,
## inspection and a refused load do not come here.
func _reevaluate_saved_achievements() -> void:
	for player_id: StringName in progression.personal_progression:
		if progression.get_personal_progression(player_id).achievements != null:
			_achievement_system.reevaluate_owner(player_id)

## AUTO quests are evaluated only at their defined points: a new game and a
## player's first personal state in this save world. Load, reconnect and backup
## recovery never evaluate, so nothing starts retroactively.
func _evaluate_auto_starts(player_id: StringName) -> void:
	if _quest_system != null and can_mutate_authoritative_state():
		_quest_system.evaluate_auto_starts(player_id)

func _on_quest_mutated(quest_id: StringName, scope: int, owner_player_id: StringName, revision: int) -> void:
	var generation := gameplay_event_generation
	quest_changed.emit(quest_id)
	if generation == gameplay_event_generation and progression.quest_revision(quest_id, owner_player_id) == revision:
		quest_state_changed.emit(quest_id, scope, owner_player_id, revision)

func _create_player_state() -> PlayerState:
	return PlayerState.new(
		Callable(ContentRegistry, "get_item"),
		Callable(self, "can_mutate_authoritative_state")
	)

func get_local_peer_id() -> int:
	return NetworkManager.local_peer_id() if NetworkManager != null else LOCAL_SINGLEPLAYER_PEER_ID

func get_local_player() -> PlayerState:
	return players.get(get_local_peer_id())

func get_player_id(peer_id: int) -> StringName:
	var attached: StringName = _attached_player_ids.get(peer_id, &"")
	if not attached.is_empty():
		return attached
	var mapped := NetworkManager.player_id_for_peer(peer_id) if NetworkManager != null else &""
	if not mapped.is_empty():
		return mapped
	return NetworkManager.local_profile_player_id() \
		if peer_id == LOCAL_SINGLEPLAYER_PEER_ID and not NetworkManager.is_multiplayer_active() else &""

func get_local_player_id() -> StringName:
	return get_player_id(get_local_peer_id())

func get_player_state_by_player_id(player_id: StringName) -> PlayerState:
	return _player_states_by_id.get(player_id) if not player_id.is_empty() else null

func has_persistent_player(player_id: StringName) -> bool:
	return not player_id.is_empty() and _player_states_by_id.has(player_id)

func persistent_player_count() -> int:
	return _player_states_by_id.size()

func persistent_player_ids() -> Array[StringName]:
	var result: Array[StringName] = []
	result.assign(_player_states_by_id.keys())
	result.sort()
	return result

func get_player_world(player_id: StringName) -> PlayerWorldState:
	var state: PlayerWorldState = _player_world_states.get(player_id)
	return state.copy() if state != null else null

func get_peer_world(peer_id: int) -> PlayerWorldState:
	return get_player_world(get_player_id(peer_id))

func get_player_world_id(player_id: StringName) -> StringName:
	var state: PlayerWorldState = _player_world_states.get(player_id)
	return state.world_id if state != null else &""

func get_peer_world_id(peer_id: int) -> StringName:
	return get_player_world_id(get_player_id(peer_id))

func get_local_player_world() -> PlayerWorldState:
	return get_peer_world(get_local_peer_id())

func player_ids_in_world(world_id: StringName) -> Array[StringName]:
	var result: Array[StringName] = []
	for player_id in _player_world_states:
		var state: PlayerWorldState = _player_world_states[player_id]
		if state.world_id == world_id:
			result.append(player_id)
	result.sort()
	return result

func peer_ids_in_world(world_id: StringName) -> Array[int]:
	var result: Array[int] = []
	for peer_id in players:
		if get_peer_world_id(peer_id) == world_id:
			result.append(peer_id)
	result.sort()
	return result

func are_peers_in_same_world(a: int, b: int) -> bool:
	var a_world := get_peer_world_id(a)
	return not a_world.is_empty() and a_world == get_peer_world_id(b)

func is_peer_in_settlement(peer_id: int) -> bool:
	return get_peer_world_id(peer_id) == PlayerWorldState.SETTLEMENT_WORLD_ID

func is_peer_in_adventure(peer_id: int) -> bool:
	var state: PlayerWorldState = _player_world_states.get(get_player_id(peer_id))
	return state != null and state.world_kind == PlayerWorldState.WorldKind.ADVENTURE

func is_local_player_in_settlement() -> bool:
	return is_peer_in_settlement(get_local_peer_id())

func is_local_player_in_adventure() -> bool:
	return is_peer_in_adventure(get_local_peer_id())

func has_active_player_adventures() -> bool:
	for state in _player_world_states.values():
		if (state as PlayerWorldState).world_kind == PlayerWorldState.WorldKind.ADVENTURE:
			return true
	return false

func move_player_to_world(
	peer_id: int,
	world_kind: PlayerWorldState.WorldKind,
	world_id: StringName,
	region_id: StringName = &"",
	entry_point_id: StringName = &""
) -> CommandResult:
	if not can_mutate_authoritative_state():
		return CommandResult.make(false, "Only the server can move a player between worlds")
	if _return_commit != ReturnCommit.IDLE:
		return CommandResult.make(false, "An expedition return is already committing")
	var player_id := get_player_id(peer_id)
	var current: PlayerWorldState = _player_world_states.get(player_id)
	if player_id.is_empty() or current == null or not players.has(peer_id):
		return CommandResult.make(false, "Unknown world-transition player")
	var candidate := PlayerWorldState.create(
		player_id, world_kind, world_id, region_id, entry_point_id, current.revision + 1
	)
	if not candidate.is_valid():
		return CommandResult.make(false, "Invalid player world destination")
	if current.world_kind == candidate.world_kind and current.world_id == candidate.world_id \
			and current.region_id == candidate.region_id and current.entry_point_id == candidate.entry_point_id:
		return CommandResult.make(false, "Player is already in that world")
	_publish_player_world(candidate)
	return CommandResult.make(true, "Player world changed")

func _publish_player_world(candidate: PlayerWorldState) -> void:
	_player_world_states[candidate.player_id] = candidate
	player_world_changed.emit(candidate.player_id, candidate.copy())

# Client-side mirror application. Equal revisions are an idempotent no-op; older
# revisions can never overwrite the currently accepted assignment.
func apply_player_world_assignment(assignment: PlayerWorldAssignment) -> bool:
	if NetworkManager.is_server() or assignment == null or not assignment.error_message.is_empty() \
			or assignment.session_id != session_id:
		return false
	var current: PlayerWorldState = _player_world_states.get(assignment.player_id)
	if current != null and assignment.revision < current.revision:
		return false
	var candidate := assignment.to_world_state()
	if not candidate.is_valid():
		return false
	if current != null and assignment.revision == current.revision:
		return current.world_id == candidate.world_id and current.region_id == candidate.region_id \
				and current.entry_point_id == candidate.entry_point_id
	_player_world_states[assignment.player_id] = candidate
	player_world_changed.emit(assignment.player_id, candidate.copy())
	return true

func apply_remote_player_world_mirror(assignment: PlayerWorldAssignment) -> bool:
	if NetworkManager.is_server() or assignment == null or assignment.player_id == get_local_player_id():
		return false
	return apply_player_world_assignment(assignment)

func has_player(peer_id: int) -> bool:
	return players.has(peer_id)

func get_player(peer_id: int) -> PlayerState:
	return players.get(peer_id)

func update_player_last_safe_position(peer_id: int, position: Vector2) -> bool:
	if not can_mutate_authoritative_state() or not position.is_finite():
		return false
	var state := get_player(peer_id)
	return state != null and state.update_last_safe_position(position)

func attach_player(peer_id: int, player_id: StringName) -> PlayerState:
	if peer_id <= 0 or player_id.is_empty():
		return null
	if players.has(peer_id):
		return players[peer_id] if get_player_id(peer_id) == player_id else null
	if _attached_player_ids.values().has(player_id):
		return null
	var state: PlayerState = _player_states_by_id.get(player_id)
	if state == null:
		state = _create_player_state()
		var start := get_start_definition(false)
		if start != null:
			state.reset(start, ContentRegistry, NetworkManager.is_authoritative_simulation())
		if NetworkManager.is_session_connected() and not NetworkManager.is_server():
			state.prepare_network_item_mirror()
		_player_states_by_id[player_id] = state
	_ensure_player_world_state(player_id)
	apply_perks(player_id)
	_add_player_state(peer_id, player_id, state)
	state.effects.paused = false
	var first_personal_state := progression.get_personal_progression(player_id) == null
	progression.ensure_personal_progression(player_id)
	if first_personal_state:
		_evaluate_auto_starts(player_id)
	if adventure.active_session != null:
		adventure.active_session.register_player(peer_id, Callable(ContentRegistry, "get_item"))
	if peer_id == get_local_peer_id():
		_connect_model_signals()
	player_registered.emit(peer_id, state)
	return state

func detach_player(peer_id: int) -> void:
	if not players.has(peer_id):
		return
	var state: PlayerState = players[peer_id]
	var player_id := get_player_id(peer_id)
	var world_state: PlayerWorldState = _player_world_states.get(player_id)
	# Leaving ends expedition participation: report the whole seconds while the
	# player is still attached, drop the fraction.
	_flush_survival(player_id, true)
	_disconnect_player_state_signals(peer_id, state)
	state.effects.paused = true
	players.erase(peer_id)
	_attached_player_ids.erase(peer_id)
	_player_runtime.erase(peer_id)
	if adventure.active_session != null:
		# PlayerState and personal progression survive by persistent player_id, but
		# expedition participation does not: disconnect forfeits this peer's
		# unsecured loot and reconnect creates an empty adventure state.
		adventure.active_session.discard_player_adventure(peer_id)
	if world_state != null and world_state.world_kind == PlayerWorldState.WorldKind.ADVENTURE:
		var session: AdventureSession = _adventure_sessions_by_world.get(ExpeditionRoute.expedition_world(world_state.world_id))
		if session != null:
			session.discard_player_adventure(peer_id)
			if peer_id == get_local_peer_id() and adventure.active_session == session:
				adventure.active_session = null
			if session.player_adventures.is_empty():
				_adventure_sessions_by_world.erase(ExpeditionRoute.expedition_world(world_state.world_id))
		_player_world_states[player_id] = PlayerWorldState.settlement(player_id, world_state.revision + 1)
		player_world_changed.emit(player_id, (_player_world_states[player_id] as PlayerWorldState).copy())
	player_unregistered.emit(peer_id)

func remove_player_state(player_id: StringName) -> void:
	var state: PlayerState = _player_states_by_id.get(player_id)
	if state == null:
		return
	var attached_peers: Array[int] = []
	for peer_id in _attached_player_ids:
		if _attached_player_ids[peer_id] == player_id:
			attached_peers.append(peer_id)
	for peer_id in attached_peers:
		detach_player(peer_id)
	state.effects.paused = true
	_player_states_by_id.erase(player_id)
	_player_world_states.erase(player_id)

func _add_player_state(peer_id: int, player_id: StringName, state: PlayerState) -> void:
	if peer_id <= 0 or player_id.is_empty() or state == null:
		return
	if NetworkManager.is_authoritative_simulation():
		state.inventory.enable_equipment_id_assignment()
	players[peer_id] = state
	_attached_player_ids[peer_id] = player_id
	_player_states_by_id[player_id] = state
	_ensure_player_world_state(player_id)
	var runtime := PlayerRuntimeState.new(peer_id)
	runtime.combat.reset(state.stats.value(&"max_stamina"))
	_player_runtime[peer_id] = runtime
	_connect_player_state_signals(peer_id, state)

func _clear_player_state_registry() -> void:
	_survival_carry.clear()
	gameplay_event_generation += 1
	_gameplay_events.reset()
	_gameplay_events = GameplayEventDispatch.new()
	_disconnect_player_model_signals()
	for state in _player_states_by_id.values():
		(state as PlayerState).effects.paused = true
	players.clear()
	_attached_player_ids.clear()
	_player_states_by_id.clear()
	_player_world_states.clear()
	_adventure_sessions_by_world.clear()
	_player_runtime.clear()
	_player_vitals_callbacks.clear()
	_player_item_callbacks.clear()

func _ensure_player_world_state(player_id: StringName) -> PlayerWorldState:
	var state: PlayerWorldState = _player_world_states.get(player_id)
	if state == null:
		state = PlayerWorldState.settlement(player_id)
		_player_world_states[player_id] = state
	return state

func _connect_player_state_signals(peer_id: int, state: PlayerState) -> void:
	if _player_vitals_callbacks.has(peer_id) or _player_item_callbacks.has(peer_id):
		_disconnect_player_state_signals(peer_id, state)
	var callback := _on_player_vitals_changed.bind(peer_id)
	state.vitals_changed.connect(callback)
	_player_vitals_callbacks[peer_id] = callback
	var item_callback := _on_player_item_state_changed.bind(peer_id)
	state.item_state_changed.connect(item_callback)
	_player_item_callbacks[peer_id] = item_callback
	# A private-state mirror replaces the StatBlock: the perks go on the new one once.
	var private_callback := _on_player_private_state_replaced.bind(peer_id)
	state.private_state_changed.connect(private_callback)
	_player_private_callbacks[peer_id] = private_callback

func _disconnect_player_state_signals(peer_id: int, state: PlayerState) -> void:
	var callback: Callable = _player_vitals_callbacks.get(peer_id, Callable())
	if callback.is_valid() and state.vitals_changed.is_connected(callback):
		state.vitals_changed.disconnect(callback)
	_player_vitals_callbacks.erase(peer_id)
	var item_callback: Callable = _player_item_callbacks.get(peer_id, Callable())
	if item_callback.is_valid() and state.item_state_changed.is_connected(item_callback):
		state.item_state_changed.disconnect(item_callback)
	_player_item_callbacks.erase(peer_id)
	var private_callback: Callable = _player_private_callbacks.get(peer_id, Callable())
	if private_callback.is_valid() and state.private_state_changed.is_connected(private_callback):
		state.private_state_changed.disconnect(private_callback)
	_player_private_callbacks.erase(peer_id)

func _on_player_private_state_replaced(peer_id: int) -> void:
	apply_perks(get_player_id(peer_id))

## Puts a player's perk effects on their StatBlock (P5) and, when attached, lets
## the live stamina follow a new maximum without refilling it.
func apply_perks(player_id: StringName) -> void:
	var state: PlayerState = _player_states_by_id.get(player_id)
	if state == null:
		return
	var personal := progression.get_personal_progression(player_id)
	state.perk_effects = PerkEffectResolver.apply_to_stats(state.stats, personal.perks.ranks() if personal != null else {}, ContentRegistry)
	for peer_id in _attached_player_ids:
		if _attached_player_ids[peer_id] == player_id:
			var runtime := get_player_runtime(peer_id)
			if runtime != null:
				runtime.combat.set_max_stamina(state.stats.value(&"max_stamina"))

func _on_player_vitals_changed(peer_id: int) -> void:
	if _applying_runtime_snapshot:
		return
	var state := get_player(peer_id)
	if state != null:
		player_health_changed.emit(peer_id, state.health, maxf(1.0, state.stats.value(&"max_health")))

func _on_player_item_state_changed(revision: int, peer_id: int) -> void:
	var player_id := get_player_id(peer_id)
	if not player_id.is_empty():
		player_item_state_changed.emit(player_id, revision)

func get_player_runtime(peer_id: int) -> PlayerRuntimeState:
	return _player_runtime.get(peer_id)

func get_player_life_id(peer_id: int) -> int:
	var runtime := get_player_runtime(peer_id)
	return runtime.life_id if runtime != null else -1

func get_player_life_phase(peer_id: int) -> int:
	var runtime := get_player_runtime(peer_id)
	return int(runtime.life_phase) if runtime != null else -1

func get_player_death_result(peer_id: int) -> RespawnResult:
	var runtime := get_player_runtime(peer_id)
	return runtime.death_result if runtime != null else null

## Read-only stamina accessors for presentation code. UI must read the runtime
## mirror through these instead of a scene component, so a client shows the
## authoritative value rather than a locally simulated one.
func get_player_stamina(peer_id: int) -> float:
	var runtime := get_player_runtime(peer_id)
	return runtime.combat.stamina if runtime != null and runtime.combat != null else 0.0

func get_player_max_stamina(peer_id: int) -> float:
	var runtime := get_player_runtime(peer_id)
	return runtime.combat.max_stamina if runtime != null and runtime.combat != null else 0.0

func _connect_model_signals() -> void:
	if player != null and player.inventory != null and not player.inventory.changed.is_connected(inventory_changed.emit):
		player.inventory.changed.connect(inventory_changed.emit)
	if settlement != null and settlement.storage != null and not settlement.storage.changed.is_connected(storage_changed.emit):
		settlement.storage.changed.connect(storage_changed.emit)
	if settlement != null and not settlement.changed.is_connected(_on_settlement_state_changed):
		settlement.changed.connect(_on_settlement_state_changed)
	if progression != null and not progression.shared_changed.is_connected(_on_shared_progression_changed):
		progression.shared_changed.connect(_on_shared_progression_changed)

func _disconnect_shared_model_signals() -> void:
	if settlement != null:
		if settlement.storage != null and settlement.storage.changed.is_connected(storage_changed.emit):
			settlement.storage.changed.disconnect(storage_changed.emit)
		if settlement.changed.is_connected(_on_settlement_state_changed):
			settlement.changed.disconnect(_on_settlement_state_changed)
	if progression != null and progression.shared_changed.is_connected(_on_shared_progression_changed):
		progression.shared_changed.disconnect(_on_shared_progression_changed)

func _on_settlement_state_changed(revision: int) -> void:
	settlement_state_changed.emit(revision)

func _on_shared_progression_changed(revision: int) -> void:
	shared_progression_changed.emit(revision)

func _disconnect_player_model_signals() -> void:
	for peer_id in players:
		var state: PlayerState = players[peer_id]
		if state.inventory != null and state.inventory.changed.is_connected(inventory_changed.emit):
			state.inventory.changed.disconnect(inventory_changed.emit)
		_disconnect_player_state_signals(peer_id, state)

func get_start_definition(report_error: bool = true) -> GameStartDefinition:
	var start := ContentRegistry.get_definition(DEFAULT_START_ID) as GameStartDefinition
	if start == null:
		if report_error:
			push_error("Missing or invalid GameStartDefinition: %s" % DEFAULT_START_ID)
		return null
	var errors: PackedStringArray = start.validate_definition(ContentRegistry)
	if not errors.is_empty():
		if report_error:
			push_error("Invalid GameStartDefinition: %s" % "; ".join(errors))
		return null
	return start

func _reset_states(start: GameStartDefinition) -> void:
	for state in players.values():
		state.reset(start, ContentRegistry, true)
		# The new StatBlock carries no perk source; a new session has no ranks.
	settlement.reset(start, ContentRegistry, true)
	progression.reset(start)
	for peer_id in players:
		progression.ensure_personal_progression(get_player_id(peer_id))
	difficulty.reset(start)
	adventure.reset()
	_adventure_sessions_by_world.clear()
	for player_id in _player_states_by_id:
		var previous: PlayerWorldState = _player_world_states.get(player_id)
		_player_world_states[player_id] = PlayerWorldState.settlement(
			player_id, previous.revision + 1 if previous != null else 1
		)

## Older sessions predate the crash-site prologue and keep all their stations.
func camp_available(flag: StringName) -> bool:
	var flags := progression.unlocked_flags
	return not flags.has(&"crash_landing") or flags.has(flag)

func start_new_game() -> bool:
	if not can_replace_gameplay_state():
		last_message = "Cannot start a new session while a gameplay event is being delivered"
		return false
	if not NetworkManager.is_authoritative_simulation():
		last_message = "Only the host can start a multiplayer session"
		return false
	if not NetworkManager.is_local_identity_activated():
		last_message = "Local player identity is not activated"
		return false
	var start: GameStartDefinition = get_start_definition()
	if start == null:
		return false
	_clear_player_state_registry()
	_create_models()
	session_id = "%s-%s" % [Time.get_unix_time_from_system(), randi()]
	play_time_seconds = 0.0
	_reset_states(start)
	_create_quest_system()
	_phase = Phase.MENU # Explicit new-session reset, not an in-session transition.
	set_phase(Phase.SETTLEMENT)
	_evaluate_auto_starts(get_local_player_id())
	last_message = "New journey started"
	session_reset.emit()
	return true

func current_difficulty() -> DifficultyDefinition:
	if adventure.active_session != null and adventure.active_session.rules != null:
		return adventure.active_session.rules.effective()
	return difficulty.effective(ContentRegistry)

func adventure_session_for_world(world_id: StringName) -> AdventureSession:
	var session: AdventureSession = _adventure_sessions_by_world.get(ExpeditionRoute.expedition_world(world_id))
	# Offline scene transitions still use the local Adventure compatibility path.
	if session == null and not NetworkManager.is_multiplayer_active() and adventure.active_session != null \
			and world_id == PlayerWorldState.adventure_world_id(adventure.active_session.context.region_id):
		return adventure.active_session
	return session

func adventure_session_for_peer(peer_id: int) -> AdventureSession:
	return adventure_session_for_world(get_peer_world_id(peer_id))

func current_difficulty_for_world(world_id: StringName) -> DifficultyDefinition:
	var session := adventure_session_for_world(world_id)
	return session.rules.effective() if session != null and session.rules != null else difficulty.effective(ContentRegistry)

func can_mutate_authoritative_state() -> bool:
	return NetworkManager.is_authoritative_simulation()

func set_phase(value: Phase) -> bool:
	if not can_mutate_authoritative_state():
		return false
	if value == _phase:
		return value != Phase.ADVENTURE
	var allowed: bool = false
	match _phase:
		Phase.MENU:
			allowed = value == Phase.SETTLEMENT and not session_id.is_empty()
		Phase.SETTLEMENT:
			allowed = value in [Phase.MENU, Phase.RESPAWNING] or (value == Phase.ADVENTURE and adventure.active_session != null)
		Phase.ADVENTURE:
			allowed = value == Phase.RESPAWNING or (value == Phase.SETTLEMENT and adventure.active_session == null)
		Phase.RESPAWNING:
			allowed = value == Phase.SETTLEMENT and adventure.active_session == null and last_death_result != null and last_death_result.success
	if not allowed:
		last_message = "Invalid session phase transition: %s -> %s" % [_phase, value]
		return false
	_phase = value
	phase_changed.emit()
	return true


func set_difficulty(id: StringName) -> bool:
	if not can_mutate_authoritative_state():
		return false
	if not difficulty.set_id(id, ContentRegistry):
		return false
	difficulty_changed.emit(id)
	return true

func set_difficulty_override(property_name: StringName, value: Variant) -> bool:
	if not can_mutate_authoritative_state():
		return false
	if not difficulty.set_override(property_name, value):
		return false
	difficulty_changed.emit(difficulty.id)
	return true

func clear_difficulty_override(property_name: StringName) -> void:
	if not can_mutate_authoritative_state():
		return
	difficulty.overrides.erase(property_name)
	difficulty_changed.emit(difficulty.id)

func can_start_quest(quest_id: StringName, context: QuestInteractionContext = null) -> CommandResult:
	if _quest_system == null:
		return CommandResult.make(false, "Quests are unavailable")
	return _quest_system.can_start_quest(quest_id, get_local_player_id(), context)

func start_quest(quest_id: StringName, player_id: StringName = &"") -> bool:
	if _gameplay_events.phase == GameplayEventDispatch.Phase.APPLYING:
		last_message = "Quest commands are unavailable during gameplay state application"
		return false
	if not can_mutate_authoritative_state():
		return false
	var actor_id := get_local_player_id() if player_id.is_empty() else player_id
	var result := _quest_system.start_quest(quest_id, actor_id)
	notifications.notify_player(actor_id, result.message)
	return result.success

func report_quest_event(type: QuestObjectiveDefinition.ObjectiveType, target_id: StringName, amount: int = 1, player_id: StringName = LOCAL_EVENT_ACTOR) -> void:
	if not can_mutate_authoritative_state():
		return
	var actor_id := get_local_player_id() if player_id == LOCAL_EVENT_ACTOR else player_id
	report_gameplay_event(GameplayEvent.new(type, actor_id, target_id, amount))

func subscribe_gameplay_events(consumer: Callable) -> void:
	_gameplay_events.subscribe(consumer)

func unsubscribe_gameplay_events(consumer: Callable) -> void:
	_gameplay_events.unsubscribe(consumer)

## Register from session setup. consumer applies canonical state synchronously,
## emits no external signals, and owns only this generation's models. The
## optional publisher receives consumer's return value in the PUBLISHING step.
func register_gameplay_state_consumer(consumer: Callable, publisher: Callable = Callable()) -> bool:
	return can_mutate_authoritative_state() and _gameplay_events.register_state_consumer(consumer, publisher)

func unregister_gameplay_state_consumer(consumer: Callable) -> bool:
	return _gameplay_events.unregister_state_consumer(consumer)

func has_pending_gameplay_events() -> bool:
	return _gameplay_events.has_pending()

func can_read_committed_gameplay_state() -> bool:
	return _return_commit != ReturnCommit.APPLYING and _gameplay_events.can_read_committed_state() \
		and not _skills().is_committing() and not _perk_committing

func can_replace_gameplay_state() -> bool:
	return _return_commit == ReturnCommit.IDLE and _gameplay_events.phase == GameplayEventDispatch.Phase.IDLE \
		and not _skills().is_committing() and not _perk_committing

# Perk purchase (P6) ---------------------------------------------------------------
# Machine-readable CommandResult codes of rank_up_perk_command(). UI and network
# read the same codes.
const PERK_OK := &"ok"
const PERK_NO_AUTHORITY := &"no_authority"
const PERK_BUSY := &"busy"
const PERK_INVALID_PLAYER := &"invalid_player"
const PERK_NO_ACTOR := &"no_actor"
const PERK_DEAD := &"dead"
const PERK_TRANSITION := &"transition"
const PERK_EXPEDITION := &"expedition"
const PERK_HURT := &"hurt"
const PERK_STALE := &"stale"
const PERK_NO_POINTS := &"no_points"
const PERK_PREREQUISITE := &"prerequisite"
const PERK_MAX_RANK := &"max_rank"
const PERK_UNKNOWN := &"unknown_perk"

## A pure reading for one player (P6): the same PerkQuote the purchase re-checks.
func quote_perk(player_id: StringName, perk_id: StringName) -> PerkQuote:
	return perks().quote(progression.get_personal_progression(player_id), perk_id)

## Host-side purchase of one rank (P6). Only a living, attached, idle player
## standing in the Settlement may invest; another party member's expedition
## does not block them. The candidate is evaluated first; ranks, derived
## stats, skill access and revision are then committed together, save/load and
## a second purchase are refused while that runs, and perk_state_changed is
## emitted exactly once afterwards. A refusal changes and announces nothing.
## expected_session_id, when given, ties the request to the screen's session.
func rank_up_perk_command(peer_id: int, perk_id: StringName, expected_rank: int, expected_revision: int,
		expected_session_id: String = "") -> CommandResult:
	if not can_mutate_authoritative_state():
		return CommandResult.make(false, "Only the host can confirm a perk", [], PERK_NO_AUTHORITY)
	if _perk_committing or _skills().is_committing() or not can_replace_gameplay_state():
		return CommandResult.make(false, "Another change is being applied", [], PERK_BUSY)
	var player_id := get_player_id(peer_id)
	var personal := progression.get_personal_progression(player_id)
	if not players.has(peer_id) or player_id.is_empty() or personal == null:
		return CommandResult.make(false, "Unknown player", [], PERK_INVALID_PLAYER)
	if session_id.is_empty() or (not expected_session_id.is_empty() and expected_session_id != session_id):
		return CommandResult.make(false, "The request belongs to another session", [], PERK_STALE)
	var runtime := get_player_runtime(peer_id)
	if runtime == null or runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE:
		return CommandResult.make(false, "Dead players cannot invest", [], PERK_DEAD)
	if NetworkManager.is_multiplayer_active() and not NetworkManager.is_peer_world_ready(peer_id):
		return CommandResult.make(false, "The world is still loading", [], PERK_TRANSITION)
	if not is_peer_in_settlement(peer_id) or phase != Phase.SETTLEMENT and not NetworkManager.is_multiplayer_active():
		return CommandResult.make(false, "Perks are invested in the Settlement", [], PERK_EXPEDITION)
	var actor := NetworkManager.authoritative_actor(peer_id)
	if actor == null or not actor.is_simulation_authority() or not actor.has_current_life() or actor.is_death_handled():
		return CommandResult.make(false, "The player has no current actor", [], PERK_NO_ACTOR)
	if actor.hurt.is_active():
		return CommandResult.make(false, "The player is staggered", [], PERK_HURT)
	if actor.dodge.is_active() or actor.return_channel > 0.0:
		return CommandResult.make(false, "The player is busy", [], PERK_BUSY)
	_perk_committing = true
	var quote := perks().try_rank_up(personal, perk_id, expected_rank, expected_revision)
	if quote.success:
		apply_perks(player_id)
	_perk_committing = false
	if not quote.success:
		return CommandResult.make(false, "Perk not bought: %s" % quote.code_name(), [], _perk_code(quote.code))
	perk_state_changed.emit(player_id, personal.perks.revision)
	return CommandResult.make(true, "Perk rank bought", [], PERK_OK)

static func _perk_code(code: PerkQuote.Code) -> StringName:
	match code:
		PerkQuote.Code.STALE_RANK, PerkQuote.Code.STALE_REVISION:
			return PERK_STALE
		PerkQuote.Code.NO_POINTS:
			return PERK_NO_POINTS
		PerkQuote.Code.PREREQUISITE:
			return PERK_PREREQUISITE
		PerkQuote.Code.MAX_RANK:
			return PERK_MAX_RANK
	return PERK_UNKNOWN

func perks() -> PerkService:
	if _perk_service == null:
		_perk_service = PerkService.new(ContentRegistry)
	return _perk_service

## Records every known player's current point total without announcing it, so
## the next achievement change compares against the right budget.
func _prime_perk_budgets() -> void:
	for player_id in progression.personal_progression:
		perks().refresh_budget(progression.personal_progression[player_id])

## A player's achievements changed: their perk budget may have too. Announces a
## new perk revision once, only when the point total really changed.
func _on_perk_state_for_effects(player_id: StringName, _revision: int) -> void:
	apply_perks(player_id)

func _on_achievement_state_for_perks(player_id: StringName, _revision: int) -> void:
	if not can_mutate_authoritative_state():
		return
	var personal := progression.get_personal_progression(player_id)
	if personal != null and perks().refresh_budget(personal):
		perk_state_changed.emit(player_id, personal.perks.revision)

func _skills() -> SkillService:
	if _skill_service == null:
		_skill_service = SkillService.new(ContentRegistry, self)
	return _skill_service

## Whether `player_id` may use `skill_id` and its final stamina cost (S4).
## Side-effect free; the HUD and constellation perks read the same answer.
func resolve_skill_access(player_id: StringName, skill_id: StringName) -> SkillAccess:
	return _skills().resolve_access(player_id, skill_id)

## Host-side activation of the skill in `slot` for `actor` (S4). While the
## commit runs, save, load and a second activation are refused; the
## player_skill_used event follows only a success.
func try_use_skill(actor: PlayerActor, slot: int) -> SkillUseResult:
	var result := _skills().try_use(actor, slot)
	if result.success:
		player_skill_used.emit(actor.peer_id, result)
	return result

## Test seam: Callable(access: SkillAccess) -> void adjusts the answer of
## resolve_skill_access(). Pass an empty Callable to remove it.
func set_skill_access_override_for_tests(override: Callable) -> void:
	_skills().set_access_override_for_tests(override)

func publish_after_gameplay_events(callback: Callable) -> void:
	_gameplay_events.publish_after_events(callback)

func event_attachment_id(player_id: StringName) -> int:
	var peer: Variant = _attached_player_ids.find_key(player_id)
	var runtime := get_player_runtime(peer) if peer != null else null
	return runtime.get_instance_id() if runtime != null else 0

func report_gameplay_event(event: GameplayEvent) -> void:
	if _accepts_gameplay_event(event):
		_gameplay_events.submit(event, _quest_system)

## The facts of one committed transaction (a craft's outputs, a return's seed
## use and completion). Each is validated like report_gameplay_event(); the
## accepted ones are queued together, so a save requested while the first is
## being observed is refused until the last has been applied (STEP 5.1).
func report_gameplay_events(events: Array[GameplayEvent]) -> void:
	var accepted: Array[GameplayEvent] = []
	for event in events:
		if _accepts_gameplay_event(event):
			accepted.append(event)
	if not accepted.is_empty():
		_gameplay_events.submit_all(accepted, _quest_system)

func _accepts_gameplay_event(event: GameplayEvent) -> bool:
	if not can_mutate_authoritative_state() or _quest_system == null or event == null \
			or event.generation != gameplay_event_generation or not event.is_valid(ContentRegistry):
		return false
	if not event.actor_player_id.is_empty():
		var world := get_player_world(event.actor_player_id)
		if world == null or event.world_revision != world.revision or event.attachment_id == 0 \
				or event.attachment_id != event_attachment_id(event.actor_player_id):
			return false
	return true

func claim_quest_reward(quest_id: StringName, player_id: StringName = &"") -> bool:
	# Compatibility API; detailed callers can inspect the transaction result.
	return claim_quest_reward_result(quest_id, player_id).success

func claim_quest_reward_result(quest_id: StringName, player_id: StringName = &"") -> CommandResult:
	if _gameplay_events.phase == GameplayEventDispatch.Phase.APPLYING:
		return CommandResult.make(false, "Quest commands are unavailable during gameplay state application")
	if not can_mutate_authoritative_state():
		return CommandResult.make(false, "Only the server can change quest state")
	var actor_id := get_local_player_id() if player_id.is_empty() else player_id
	# Callers without a run (the Milo callback, the reward request, which has no run)
	# mean the current run. STEP 5-4 intents carry an explicit expected run.
	var current := progression.get_quest_state(quest_id, actor_id, ContentRegistry)
	var result := _quest_system.claim_reward(quest_id, actor_id, current.run_id if current != null else -1)
	# Local callers only; remote players claim through QuestReplicationService
	# intents, which report their own result once.
	notifications.notify_player(actor_id, result.message, false)
	return result

## STEP 5-4 intent commands. QuestReplicationService has already validated the
## sender, attachment, world, living actor and (for NPC actions) the approved
## conversation and its distance. These apply the quest and achievement rules
## and do not notify: the caller reports each result exactly once.
func report_npc_conversation(player_id: StringName, npc_id: StringName) -> CommandResult:
	var gate := _intent_gate()
	if not gate.success:
		return gate
	report_gameplay_event(GameplayEvent.new(QuestObjectiveDefinition.ObjectiveType.TALK_TO_NPC, player_id, npc_id, 1))
	return CommandResult.make(true, "Talking to %s" % npc_id)

func village_loot_for_peer(peer_id: int) -> InventoryModel:
	if not can_mutate_authoritative_state() or get_peer_world_id(peer_id) != PlayerWorldState.adventure_world_id(&"mouse_village_region"):
		return null
	var session := adventure_session_for_peer(peer_id)
	var personal := session.get_player_adventure(peer_id) if session != null and session.result == AdventureSession.Result.ACTIVE else null
	return personal.unsecured_loot if personal != null else null

## Called after the host has checked the merchant, reach, world and actor.
func trade_village_item(peer_id: int, item_id: StringName, action: QuestIntentCommand.Action, quantity: int,
		batch: VillageTradeBatch = null) -> CommandResult:
	var gate := _intent_gate()
	if not gate.success:
		return gate
	var player := get_player(peer_id)
	if player == null or get_peer_world_id(peer_id) != PlayerWorldState.adventure_world_id(&"mouse_village_region"):
		return CommandResult.make(false, "DIALOGUE_TRADE_INVALID", [], &"stale_world")
	if not can_replace_gameplay_state():
		return CommandResult.make(false, "DIALOGUE_TRADE_INVALID", [], &"actor_busy")
	match action:
		QuestIntentCommand.Action.BUY_BATCH:
			return VillageTradeService.buy_batch(player.inventory, batch)
		QuestIntentCommand.Action.SELL_BATCH:
			return VillageTradeService.sell_batch(village_loot_for_peer(peer_id), player.inventory, batch)
		QuestIntentCommand.Action.SELL_LOOT:
			return VillageTradeService.sell_loot(village_loot_for_peer(peer_id), player.inventory, item_id, quantity)
		QuestIntentCommand.Action.BUY, QuestIntentCommand.Action.SELL:
			return VillageTradeService.exchange(player.inventory, item_id, action == QuestIntentCommand.Action.BUY, quantity)
	return CommandResult.make(false, "DIALOGUE_TRADE_INVALID", [], &"invalid_action")

func start_quest_command(quest_id: StringName, player_id: StringName, context: QuestInteractionContext,
		expected_previous_run: int) -> CommandResult:
	var gate := _intent_gate()
	return _quest_system.start_quest(quest_id, player_id, context, expected_previous_run) if gate.success else gate

func report_quest_command(quest_id: StringName, player_id: StringName, context: QuestInteractionContext,
		expected_run: int) -> CommandResult:
	var gate := _intent_gate()
	return _quest_system.report_quest(quest_id, player_id, context, expected_run) if gate.success else gate

func claim_quest_reward_command(quest_id: StringName, player_id: StringName, expected_run: int) -> CommandResult:
	var gate := _intent_gate()
	return _quest_system.claim_reward(quest_id, player_id, expected_run) if gate.success else gate

func claim_achievement_reward_command(player_id: StringName, achievement_id: StringName) -> CommandResult:
	var gate := _intent_gate()
	if not gate.success:
		return gate
	if _achievement_system == null:
		return CommandResult.make(false, "Achievements are unavailable")
	return _achievement_system.claim_reward(player_id, achievement_id, player_id)

func _intent_gate() -> CommandResult:
	if _gameplay_events.phase == GameplayEventDispatch.Phase.APPLYING:
		return CommandResult.make(false, "Quest commands are unavailable during gameplay state application")
	if not can_mutate_authoritative_state() or _quest_system == null:
		return CommandResult.make(false, "Only the server can change quest state")
	return CommandResult.make(true)

func get_shared_quest_states() -> Dictionary[StringName, QuestState]:
	return progression.shared_quest_states

func get_local_personal_quest_states() -> Dictionary[StringName, QuestState]:
	var personal := progression.get_personal_progression(get_local_player_id())
	return personal.quest_states if personal != null else {}

func make_quest_snapshot(quest_id: StringName, owner_player_id: StringName = &"") -> QuestStateSnapshot:
	if not can_mutate_authoritative_state():
		return null
	var definition := ContentRegistry.get_definition(quest_id) as QuestDefinition
	var state := progression.get_quest_state(quest_id, owner_player_id, ContentRegistry)
	if definition == null or state == null:
		return null
	var owner := owner_player_id if definition.scope == QuestDefinition.Scope.PERSONAL else &""
	var snapshot := QuestStateSnapshot.from_state(definition, state, owner, progression.quest_revision(quest_id, owner))
	return snapshot if snapshot.error_message.is_empty() else null

func quest_snapshots_for_player(player_id: StringName) -> Array[QuestStateSnapshot]:
	var result: Array[QuestStateSnapshot] = []
	for quest_id in progression.shared_quest_states:
		var snapshot := make_quest_snapshot(quest_id)
		if snapshot != null:
			result.append(snapshot)
	var personal := progression.get_personal_progression(player_id)
	if personal != null:
		for quest_id in personal.quest_states:
			var snapshot := make_quest_snapshot(quest_id, player_id)
			if snapshot != null:
				result.append(snapshot)
	return result

func apply_quest_network_snapshot(snapshot: QuestStateSnapshot, publish: bool = true) -> bool:
	if not NetworkManager.is_session_connected() or NetworkManager.is_server() \
			or snapshot == null or not snapshot.error_message.is_empty():
		return false
	var owner := snapshot.owner_player_id if snapshot.scope == QuestDefinition.Scope.PERSONAL else &""
	if not progression.accept_quest_revision(snapshot.quest_id, owner, snapshot.revision):
		return false
	var definition := ContentRegistry.get_definition(snapshot.quest_id) as QuestDefinition
	if definition == null:
		return false
	var state := progression.get_quest_state(snapshot.quest_id, owner, ContentRegistry)
	if state == null:
		state = QuestState.new(snapshot.quest_id)
		state.initialize(definition)
		if not progression.set_quest_state(snapshot.quest_id, owner, state, ContentRegistry):
			return false
	# Values only: the mirror object stays the one listeners hold.
	state.apply_record(snapshot.record)
	if publish:
		quest_changed.emit(snapshot.quest_id)
	return true

## Owner-private achievement snapshot of player_id (authority), or null.
func make_achievement_snapshot(player_id: StringName) -> AchievementStateSnapshot:
	if not can_mutate_authoritative_state():
		return null
	var personal := progression.get_personal_progression(player_id)
	if personal == null:
		return null
	return AchievementStateSnapshot.from_state(player_id, personal.achievements)

## Client mirror of the local player's achievements. Older or repeated
## revisions are discarded; the mirror object is updated in place.
func apply_achievement_network_snapshot(snapshot: AchievementStateSnapshot, publish: bool = true) -> bool:
	if not NetworkManager.is_session_connected() or NetworkManager.is_server() or snapshot == null 			or not snapshot.error_message.is_empty() or snapshot.owner_player_id != get_local_player_id():
		return false
	if not progression.accept_achievement_revision(snapshot.owner_player_id, snapshot.revision):
		return false
	var personal := progression.ensure_personal_progression(snapshot.owner_player_id)
	var incoming := snapshot.to_state()
	if personal.achievements == null and incoming != null:
		personal.achievements = AchievementState.new(snapshot.owner_player_id)
	if personal.achievements != null:
		personal.achievements.mirror_values(incoming, snapshot.revision)
	if publish:
		achievement_state_changed.emit(snapshot.owner_player_id, snapshot.revision)
	return true

## Drops client quest mirrors a completed baseline batch did not contain.
## keys: "<owner>/<quest_id>" with owner "" for shared quests.
func retain_quest_mirrors(keys: Dictionary) -> Array[StringName]:
	var removed: Array[StringName] = []
	if NetworkManager.is_server():
		return removed
	for quest_id in progression.shared_quest_states.keys():
		if not keys.has("/%s" % quest_id):
			progression.shared_quest_states.erase(quest_id)
			removed.append(quest_id)
	var local := get_local_player_id()
	var personal := progression.get_personal_progression(local)
	if personal != null:
		for quest_id in personal.quest_states.keys():
			if not keys.has("%s/%s" % [local, quest_id]):
				personal.quest_states.erase(quest_id)
				removed.append(quest_id)
	# Keep revision tombstones until the transport resets this progression.
	# A delayed update must not resurrect a quest absent from the baseline.
	return removed

func begin_adventure(exit_id: StringName, region_id: StringName, entry_id: StringName) -> AdventureContext:
	if not can_mutate_authoritative_state():
		return null
	var check: CommandResult = can_use_exit(exit_id, region_id)
	var exit := ContentRegistry.get_definition(exit_id) as SettlementExitDefinition
	if not check.success or exit == null or entry_id != exit.entry_point_id:
		last_message = check.message if not check.success else "Invalid entry point"
		return null
	return _start_expedition(exit_id, region_id, entry_id)

func _start_expedition(exit_id: StringName, region_id: StringName, entry_id: StringName) -> AdventureContext:
	var context := AdventureContext.new(region_id, exit_id, entry_id, difficulty.id, session_id)
	context.prepared_inventory = player.inventory.to_array()
	adventure.active_session = AdventureSession.new(context, Callable(ContentRegistry, "get_item"))
	adventure.active_session.set_compatibility_peer_id(get_local_peer_id(), Callable(ContentRegistry, "get_item"))
	for peer_id in players:
		adventure.active_session.register_player(peer_id, Callable(ContentRegistry, "get_item"))
	adventure.active_session.rules = AdventureRulesSnapshot.new(difficulty.effective(ContentRegistry))
	var runtime := get_player_runtime(get_local_peer_id())
	if runtime != null:
		runtime.death_result = null
	var local_world := get_local_player_world()
	if local_world != null and local_world.world_kind != PlayerWorldState.WorldKind.ADVENTURE:
		move_player_to_world(
			get_local_peer_id(), PlayerWorldState.WorldKind.ADVENTURE,
			PlayerWorldState.adventure_world_id(region_id), region_id, entry_id
		)
	set_phase(Phase.ADVENTURE)
	adventure_started.emit(context)
	return context

func collect_adventure_loot(item_id: StringName, amount: int, peer_id: int = -1) -> InventoryResult:
	if not can_mutate_authoritative_state():
		return InventoryResult.make(amount, 0, "Only the server can collect loot")
	if adventure.active_session == null:
		return InventoryResult.make(amount, 0, "no active adventure")
	var owner_peer_id := get_local_peer_id() if peer_id < 0 else peer_id
	var personal := adventure.active_session.get_player_adventure(owner_peer_id)
	if personal == null:
		return InventoryResult.make(amount, 0, "unknown adventure player")
	return _grant_adventure_loot(personal, owner_peer_id, item_id, amount)

func collect_adventure_loot_for_peer(item_id: StringName, amount: int, peer_id: int) -> InventoryResult:
	if not can_mutate_authoritative_state():
		return InventoryResult.make(amount, 0, "Only the server can collect loot")
	var session := adventure_session_for_peer(peer_id)
	var personal := session.get_player_adventure(peer_id) if session != null else null
	if personal == null:
		return InventoryResult.make(amount, 0, "Unknown adventure player")
	return _grant_adventure_loot(personal, peer_id, item_id, amount)

func _grant_adventure_loot(personal: PlayerAdventureState, peer_id: int, item_id: StringName, amount: int) -> InventoryResult:
	var inventory := personal.unsecured_loot
	inventory.begin_update()
	var result := inventory.add_granted_item(item_id, amount)
	if result.changed > 0:
		report_gameplay_event(GameplayEvent.collect_item(get_player_id(peer_id), item_id, result.changed))
		publish_after_gameplay_events(func() -> void:
			inventory.end_update()
			inventory_changed.emit()
		)
	else:
		inventory.end_update()
	return result

func record_enemy_kill(enemy_id: StringName, killer_player_id: StringName = LOCAL_EVENT_ACTOR) -> void:
	if not can_mutate_authoritative_state():
		return
	if adventure.active_session == null:
		return
	adventure.active_session.record_kill(enemy_id)
	var actor_id := get_local_player_id() if killer_player_id == LOCAL_EVENT_ACTOR else killer_player_id
	report_gameplay_event(GameplayEvent.kill_enemy(actor_id, enemy_id))

func record_enemy_kill_for_world(
	world_id: StringName,
	enemy_id: StringName,
	killer_player_id: StringName = LOCAL_EVENT_ACTOR,
	killed_by_traffic: bool = false
) -> void:
	if not can_mutate_authoritative_state():
		return
	var session := adventure_session_for_world(world_id)
	if session == null:
		return
	session.record_kill(enemy_id)
	var actor_id := get_local_player_id() if killer_player_id == LOCAL_EVENT_ACTOR else killer_player_id
	var kill := GameplayEvent.kill_enemy(actor_id, enemy_id)
	if killed_by_traffic and not actor_id.is_empty():
		# One death, one normal kill, and a distinct personal achievement fact.
		var traffic := GameplayEvent.new(QuestObjectiveDefinition.ObjectiveType.PIGEON_TRAFFIC_KILL, actor_id, enemy_id)
		report_gameplay_events([kill, traffic])
	else:
		report_gameplay_event(kill)

## Adds the frame's time for every attached, living player on an expedition.
## Carry from an earlier world revision (a previous expedition, a death or a
## path that did not flush) is discarded rather than counted twice.
func _accumulate_survival(delta: float) -> void:
	if not can_mutate_authoritative_state() or delta <= 0.0:
		return
	for peer_id in players:
		var player_id := get_player_id(peer_id)
		var world: PlayerWorldState = _player_world_states.get(player_id)
		var runtime := get_player_runtime(peer_id)
		if world == null or world.world_kind != PlayerWorldState.WorldKind.ADVENTURE \
				or runtime == null or runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE:
			continue
		var carry: Array = _survival_carry.get(player_id, [])
		if carry.is_empty() or carry[0] != world.revision:
			carry = [world.revision, 0.0]
		carry[1] = float(carry[1]) + delta
		_survival_carry[player_id] = carry
		if carry[1] >= SURVIVAL_BATCH_SECONDS:
			_flush_survival(player_id)

## Reports the whole seconds carried for player_id while it is still in the
## expedition world the time was spent in. ending: participation ends here, so
## the remaining fraction is dropped.
func _flush_survival(player_id: StringName, ending: bool = false) -> void:
	var seconds := _take_survival_seconds(player_id, ending)
	if seconds > 0:
		report_gameplay_event(_survival_fact(player_id, seconds))

func _take_survival_seconds(player_id: StringName, ending: bool) -> int:
	var carry: Array = _survival_carry.get(player_id, [])
	if carry.is_empty():
		return 0
	var world: PlayerWorldState = _player_world_states.get(player_id)
	var whole := int(floorf(float(carry[1])))
	if ending:
		_survival_carry.erase(player_id)
	else:
		carry[1] = float(carry[1]) - whole
	return whole if world != null and world.revision == carry[0] else 0

func _survival_fact(player_id: StringName, seconds: int) -> GameplayEvent:
	var type := QuestObjectiveDefinition.ObjectiveType.SURVIVE_DURATION
	return GameplayEvent.new(type, player_id, QuestObjectiveDefinition.fixed_target(type), seconds)

## consume_return_item: the local player's return channel completed and pays
## one return_seed. The seed, the return and both facts (COMPLETE_ADVENTURE,
## USE_ITEM) commit as one transaction (STEP 5.1): every fallible check runs
## before anything changes, and a save is refused until both facts are applied.
## A RETURN_ITEM_ESCAPE needs the seed; a NORMAL_ESCAPE never consumes one.
func finish_adventure(result: AdventureSession.Result, consume_return_item: bool = false) -> String:
	if not can_mutate_authoritative_state():
		return "Only the server can finish an adventure"
	if not can_replace_gameplay_state():
		return "An expedition return or gameplay event is already committing"
	if adventure.active_session == null:
		return "No active adventure"
	if result == AdventureSession.Result.DEATH:
		return handle_player_death(get_local_peer_id(), player.last_safe_position).summary()
	if result != AdventureSession.Result.NORMAL_ESCAPE and result != AdventureSession.Result.RETURN_ITEM_ESCAPE:
		return "An expedition must end through an escape or death"
	# Temporary party-wide finish policy. Future individual extraction should be a
	# separate finish_player_adventure(peer_id) operation, not an implicit branch.
	var loot: Array[ItemStack] = []
	for personal in adventure.active_session.player_adventures.values():
		loot.append_array((personal as PlayerAdventureState).unsecured_loot.stacks())
	var loot_error := settlement._secure_items_error(loot)
	if not loot_error.is_empty():
		last_message = loot_error
		return last_message
	if (result == AdventureSession.Result.RETURN_ITEM_ESCAPE) != consume_return_item \
			or (consume_return_item and player.inventory.count(&"return_seed") < 1):
		last_message = "Return item unavailable"
		return last_message
	var bag := player.inventory
	_return_commit = ReturnCommit.APPLYING
	bag.begin_update()
	settlement.begin_update()
	if consume_return_item and bag.remove_item(&"return_seed", 1).changed != 1:
		settlement.end_update()
		bag.end_update()
		_return_commit = ReturnCommit.IDLE
		last_message = "Return item cannot be consumed"
		return last_message
	adventure.active_session.result = result
	var finished_region := adventure.active_session.context.region_id if adventure.active_session.context != null else &""
	if finished_region in ForestRoute.ALL_REGIONS:
		finished_region = &"forest_region"
	var finisher := get_local_player_id()
	var survival_seconds := _take_survival_seconds(finisher, true)
	var secured: CommandResult = settlement.secure_loot(loot)
	var discoveries_changed := false
	for point in adventure.active_session.discovered_escape_points:
		if not progression.discovered_escape_points.has(point):
			progression.discovered_escape_points.append(point)
			discoveries_changed = true
	if discoveries_changed:
		progression.mark_shared_changed()
	last_message = "Expedition secured: %d loot stacks" % loot.size() if secured.success else "Storage full: %d loot stacks retained in pending storage" % loot.size()
	var summary := last_message
	adventure.active_session = null
	var local_world := get_local_player_world()
	if local_world != null and local_world.world_kind == PlayerWorldState.WorldKind.ADVENTURE:
		_publish_player_world(PlayerWorldState.settlement(finisher, local_world.revision + 1))
	_report_return_facts(finisher, finished_region, consume_return_item, survival_seconds)
	_return_commit = ReturnCommit.PUBLISHING
	settlement.end_update()
	bag.end_update()
	set_phase(Phase.SETTLEMENT)
	adventure_finished.emit(result, summary)
	_return_commit = ReturnCommit.IDLE
	return summary

## One COMPLETE_ADVENTURE per participant per successful escape (normal or
## return item), with the USE_ITEM of the seed that paid for a return item
## escape, queued together; deaths, aborts and disconnects never reach this.
func _report_return_facts(player_id: StringName, region_id: StringName, used_return_item: bool, survival_seconds: int) -> void:
	var facts: Array[GameplayEvent] = []
	# The time was verified in the old world before it was retired. Publish it
	# with this return's facts using the committed attachment and destination.
	if survival_seconds > 0:
		facts.append(_survival_fact(player_id, survival_seconds))
	if not player_id.is_empty() and not region_id.is_empty():
		facts.append(GameplayEvent.new(QuestObjectiveDefinition.ObjectiveType.COMPLETE_ADVENTURE, player_id, region_id, 1))
	if used_return_item and not player_id.is_empty():
		facts.append(GameplayEvent.new(QuestObjectiveDefinition.ObjectiveType.USE_ITEM, player_id, &"return_seed", 1))
	report_gameplay_events(facts)

func handle_player_death(peer_id: int, death_position: Vector2, life_id: int = -1) -> RespawnResult:
	if not can_mutate_authoritative_state():
		return RespawnResult.failure("Only the server can resolve player death")
	var state := get_player(peer_id)
	var runtime := get_player_runtime(peer_id)
	if state == null or runtime == null:
		return RespawnResult.failure("Unknown player peer")
	var expected_life_id := runtime.life_id if life_id < 0 else life_id
	if not is_current_life(peer_id, expected_life_id):
		return RespawnResult.failure("Ignored death callback from a retired actor")
	if runtime.death_result != null:
		return runtime.death_result
	if phase not in [Phase.SETTLEMENT, Phase.ADVENTURE]:
		return RespawnResult.failure("Death unavailable in this session phase")
	# Validate all dependencies before changing phase, pause flags or possessions.
	var start: GameStartDefinition = get_start_definition(false)
	var rules: DifficultyDefinition = current_difficulty_for_world(get_peer_world_id(peer_id))
	if start == null or rules == null or not death_position.is_finite():
		return RespawnResult.failure("Cannot resolve death: invalid start configuration, difficulty or position")
	var individual_multiplayer_death := NetworkManager.is_multiplayer_active()
	if not individual_multiplayer_death and not set_phase(Phase.RESPAWNING):
		return RespawnResult.failure(last_message)
	runtime.life_phase = PlayerRuntimeState.LifePhase.DEAD
	state.effects.paused = true
	player_life_changed.emit(peer_id, runtime.life_id, runtime.life_phase)
	var peer_adventure_session := adventure_session_for_peer(peer_id) if NetworkManager.is_multiplayer_active() else adventure.active_session
	var personal_adventure := peer_adventure_session.get_player_adventure(peer_id) if peer_adventure_session != null else null
	var dead_player_id := get_player_id(peer_id)
	# Survival time ends at the death; it is reported while the player is still
	# in the world where it was spent.
	_flush_survival(dead_player_id, true)
	state.begin_item_update()
	runtime.death_result = DeathResolutionService.resolve(state, settlement, adventure, rules, death_position, start.respawn_policy, start.survival_config, session_id, Callable(ContentRegistry, "get_item"), not individual_multiplayer_death, personal_adventure, peer_id, dead_player_id, peer_adventure_session, get_peer_world(peer_id).region_id)
	# Only this first resolution of this life reports the death; a repeated
	# callback returns the cached result above without reaching here.
	report_gameplay_event(GameplayEvent.new(QuestObjectiveDefinition.ObjectiveType.PLAYER_DEATH, dead_player_id,
		QuestObjectiveDefinition.fixed_target(QuestObjectiveDefinition.ObjectiveType.PLAYER_DEATH), 1))
	publish_after_gameplay_events(func() -> void: state.end_item_update())
	runtime.life_phase = PlayerRuntimeState.LifePhase.RESPAWNING
	var death_summary := runtime.death_result.summary()
	notifications.notify_peer(peer_id, death_summary)
	player_life_changed.emit(peer_id, runtime.life_id, runtime.life_phase)
	player_died.emit(peer_id, runtime.death_result)
	if not individual_multiplayer_death:
		adventure.active_session = null
		adventure_finished.emit(AdventureSession.Result.DEATH, death_summary)
	return runtime.death_result

func complete_respawn(peer_id: int) -> void:
	if not can_mutate_authoritative_state():
		return
	var state := get_player(peer_id)
	if state == null:
		return
	if not NetworkManager.is_multiplayer_active() and phase == Phase.RESPAWNING:
		var world := get_peer_world(peer_id)
		if world != null and world.world_kind != PlayerWorldState.WorldKind.SETTLEMENT:
			move_player_to_world(
				peer_id, PlayerWorldState.WorldKind.SETTLEMENT,
				PlayerWorldState.SETTLEMENT_WORLD_ID
			)
		if set_phase(Phase.SETTLEMENT):
			state.effects.paused = false

func arm_player_life(peer_id: int) -> int:
	# Each actor receives a transient generation token; late signals from a retired
	# actor cannot affect a new life after its peer-specific result is cleared.
	if phase in [Phase.SETTLEMENT, Phase.ADVENTURE]:
		var state := get_player(peer_id)
		var runtime := get_player_runtime(peer_id)
		if state == null or runtime == null:
			return -1
		var completed_result := runtime.death_result
		runtime.life_id += 1
		runtime.life_phase = PlayerRuntimeState.LifePhase.ALIVE
		runtime.death_result = null
		state.effects.paused = false
		if completed_result != null:
			# Respawn policy: a new life starts with full stamina. World transitions
			# without a death keep the current value.
			runtime.combat.reset(state.stats.value(&"max_stamina"))
		player_life_changed.emit(peer_id, runtime.life_id, runtime.life_phase)
		if completed_result != null:
			player_respawned.emit(peer_id, completed_result)
		return runtime.life_id
	return -1

func is_current_life(peer_id: int, life_id: int) -> bool:
	var runtime := get_player_runtime(peer_id)
	return runtime != null and runtime.life_id == life_id

func apply_player_runtime_snapshot(snapshot: PlayerRuntimeSnapshot) -> bool:
	if NetworkManager.is_server() or snapshot == null or not snapshot.error_message.is_empty() or not has_player(snapshot.peer_id):
		return false
	if not is_finite(snapshot.health) or not is_finite(snapshot.max_health) \
		or snapshot.max_health <= 0.0 or snapshot.health < 0.0 or snapshot.health > snapshot.max_health:
		return false
	var runtime := get_player_runtime(snapshot.peer_id)
	var state := get_player(snapshot.peer_id)
	if runtime == null or state == null or snapshot.life_id < runtime.life_id:
		return false
	runtime.life_id = snapshot.life_id
	runtime.life_phase = snapshot.life_phase as PlayerRuntimeState.LifePhase
	_applying_runtime_snapshot = true
	var applied := state.apply_replicated_health(snapshot.health, snapshot.max_health)
	_applying_runtime_snapshot = false
	if not applied:
		return false
	_mirror_combat_runtime(runtime, snapshot.peer_id, snapshot.stamina, snapshot.max_stamina)
	player_life_changed.emit(snapshot.peer_id, runtime.life_id, runtime.life_phase)
	player_health_changed.emit(snapshot.peer_id, snapshot.health, snapshot.max_health)
	return true

## Applies the throttled combat mirror on a client. The existing
## CombatRuntimeState object is updated in place because scene components hold a
## reference to it; replacing it would silently detach every CombatComponent.
func apply_player_combat_runtime_snapshot(snapshot: PlayerCombatRuntimeSnapshot) -> bool:
	if NetworkManager.is_server() or snapshot == null or not snapshot.error_message.is_empty() \
		or not has_player(snapshot.peer_id):
		return false
	var runtime := get_player_runtime(snapshot.peer_id)
	if runtime == null or runtime.combat == null:
		return false
	return _mirror_combat_runtime(runtime, snapshot.peer_id, snapshot.stamina, snapshot.max_stamina)

func _mirror_combat_runtime(
	runtime: PlayerRuntimeState, peer_id: int, stamina: float, max_stamina: float
) -> bool:
	if runtime == null or runtime.combat == null:
		return false
	var changed := not is_equal_approx(runtime.combat.stamina, stamina) \
		or not is_equal_approx(runtime.combat.max_stamina, max_stamina)
	if not runtime.combat.apply_values(stamina, max_stamina):
		return false
	if changed:
		player_combat_runtime_changed.emit(peer_id, stamina, max_stamina)
	return true

func can_use_exit(exit_id: StringName, region_id: StringName) -> CommandResult:
	if NetworkManager.is_multiplayer_active():
		return can_peer_use_exit(get_local_peer_id(), exit_id, region_id)
	if phase != Phase.SETTLEMENT:
		return CommandResult.make(false, "Exit use requires settlement state")
	return ExitService.check(exit_id, region_id, progression, settlement, adventure, ContentRegistry)

func can_peer_use_exit(peer_id: int, exit_id: StringName, region_id: StringName) -> CommandResult:
	if not can_mutate_authoritative_state():
		return CommandResult.make(false, "Only the server can authorize a world transition")
	if not has_player(peer_id) or not is_peer_in_settlement(peer_id):
		return CommandResult.make(false, "Exit use requires this player to be in the settlement")
	var runtime := get_player_runtime(peer_id)
	if runtime == null or runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE:
		return CommandResult.make(false, "Only a living player can enter an adventure")
	# ExitService's phase check is satisfied by the safe-boundary compatibility
	# phase while multiplayer player location comes from PlayerWorldState.
	return ExitService.check(exit_id, region_id, progression, settlement, adventure, ContentRegistry, true)

func begin_player_adventure(peer_id: int, exit_id: StringName, region_id: StringName) -> CommandResult:
	var check := can_peer_use_exit(peer_id, exit_id, region_id)
	var exit := ContentRegistry.get_definition(exit_id) as SettlementExitDefinition
	var region := ContentRegistry.get_definition(region_id) as RegionDefinition
	if not check.success or exit == null or region == null \
			or not region.entry_point_ids.has(exit.entry_point_id):
		return check if not check.success else CommandResult.make(false, "Invalid adventure entry point")
	return _join_expedition(peer_id, exit_id, region, exit.entry_point_id)

## Only the local host, after server preflight. Transfer just their participation
## when crossing expedition boundaries, leaving other players in the old world.
func debug_move_host(region_id: StringName, entry_id: StringName) -> CommandResult:
	var region := ContentRegistry.get_definition(region_id) as RegionDefinition
	if not debug_map_warp or not NetworkManager.is_host_session_ready() or region == null \
			or not region.entry_point_ids.has(entry_id) or not can_replace_gameplay_state():
		return CommandResult.make(false, "Host debug travel unavailable")
	var peer := get_local_peer_id()
	var previous := adventure_session_for_peer(peer)
	if is_local_player_in_adventure() and (previous == null or previous.get_player_adventure(peer) == null):
		return CommandResult.make(false, "Adventure participation is unavailable")
	var target := PlayerWorldState.adventure_world_id(region_id)
	if previous != null and previous == adventure_session_for_world(target):
		return move_player_to_world(peer, PlayerWorldState.WorldKind.ADVENTURE, target, region_id, entry_id)
	return _join_expedition(peer, &"", region, entry_id, previous)

func _join_expedition(peer_id: int, exit_id: StringName, region: RegionDefinition, entry_id: StringName,
		previous: AdventureSession = null) -> CommandResult:
	var region_id := region.id
	var world_id := PlayerWorldState.adventure_world_id(region_id)
	var session_key := ExpeditionRoute.expedition_world(world_id)
	var session: AdventureSession = _adventure_sessions_by_world.get(session_key)
	if session == null:
		var context := AdventureContext.new(region_id, exit_id, entry_id, difficulty.id, session_id)
		var owner_state := get_player(peer_id)
		context.prepared_inventory = owner_state.inventory.to_array() if owner_state != null else []
		session = AdventureSession.new(context, Callable(ContentRegistry, "get_item"))
		session.player_adventures.clear()
		session.rules = AdventureRulesSnapshot.new(difficulty.effective(ContentRegistry))
		_adventure_sessions_by_world[session_key] = session
	if previous != null:
		session.player_adventures[peer_id] = previous.get_player_adventure(peer_id)
	else:
		session.register_player(peer_id, Callable(ContentRegistry, "get_item"))
	var moved := move_player_to_world(
		peer_id, PlayerWorldState.WorldKind.ADVENTURE, world_id, region_id, entry_id
	)
	if not moved.success:
		session.discard_player_adventure(peer_id)
		if session.player_adventures.is_empty():
			_adventure_sessions_by_world.erase(session_key)
		return moved
	if previous != null:
		previous.discard_player_adventure(peer_id)
		if previous.player_adventures.is_empty():
			_adventure_sessions_by_world.erase(ExpeditionRoute.expedition_world(
					PlayerWorldState.adventure_world_id(previous.context.region_id)))
	if peer_id == get_local_peer_id():
		adventure.active_session = session
	# Multiplayer keeps the compatibility phase at the safe-boundary value. The
	# per-player world registry is authoritative for location.
	if not NetworkManager.is_multiplayer_active():
		set_phase(Phase.ADVENTURE)
	if previous == null:
		adventure_started.emit(session.context)
	return CommandResult.make(true, "Entering %s" % region.display_name)

func finish_player_adventure(peer_id: int, result: AdventureSession.Result, consume_return_item: bool = false, return_position: Vector2 = Vector2.INF) -> CommandResult:
	if not can_mutate_authoritative_state():
		return CommandResult.make(false, "Only the server can finish a player adventure")
	if not can_replace_gameplay_state():
		return CommandResult.make(false, "An expedition return or gameplay event is already committing")
	var world_state: PlayerWorldState = _player_world_states.get(get_player_id(peer_id))
	if world_state == null or world_state.world_kind != PlayerWorldState.WorldKind.ADVENTURE:
		return CommandResult.make(false, "Player is not in an adventure")
	if result != AdventureSession.Result.NORMAL_ESCAPE and result != AdventureSession.Result.RETURN_ITEM_ESCAPE:
		return CommandResult.make(false, "An expedition must end through an escape")
	var session: AdventureSession = _adventure_sessions_by_world.get(ExpeditionRoute.expedition_world(world_state.world_id))
	var personal := session.get_player_adventure(peer_id) if session != null else null
	if personal == null:
		return CommandResult.make(false, "Adventure participation is unavailable")
	# Stage all fallible checks before any item, participation or world mutation.
	var candidate := PlayerWorldState.settlement(get_player_id(peer_id), world_state.revision + 1)
	if not candidate.is_valid() or not players.has(peer_id):
		return CommandResult.make(false, "Invalid Settlement destination")
	var loot := personal.unsecured_loot.stacks()
	var loot_error := settlement._secure_items_error(loot)
	if not loot_error.is_empty():
		return CommandResult.make(false, loot_error)
	var state := get_player(peer_id)
	if consume_return_item != (result == AdventureSession.Result.RETURN_ITEM_ESCAPE) \
			or (consume_return_item and state.inventory.count(&"return_seed") < 1):
		return CommandResult.make(false, "Return item unavailable")
	var finished_region := session.context.region_id if session.context != null else &""
	if finished_region in ExpeditionRoute.ROADS:
		finished_region = world_state.region_id
	_return_commit = ReturnCommit.APPLYING
	state.begin_item_update()
	state.inventory.begin_update()
	settlement.begin_update()
	if consume_return_item:
		if state.inventory.remove_item(&"return_seed", 1).changed != 1:
			settlement.end_update()
			state.inventory.end_update()
			state.end_item_update()
			_return_commit = ReturnCommit.IDLE
			return CommandResult.make(false, "Return item cannot be consumed")
	var survival_seconds := _take_survival_seconds(world_state.player_id, true)
	var secured := settlement.secure_loot(loot)
	session.discard_player_adventure(peer_id)
	if peer_id == get_local_peer_id() and adventure.active_session == session:
		adventure.active_session = null
	if session.player_adventures.is_empty():
		_adventure_sessions_by_world.erase(ExpeditionRoute.expedition_world(world_state.world_id))
	if return_position.is_finite():
		state.last_safe_position = return_position
	# Runtime and spawn listeners still receive the world assignment here. Save
	# and export remain closed until the whole result has reached every consumer.
	_publish_player_world(candidate)
	_report_return_facts(candidate.player_id, finished_region, consume_return_item, survival_seconds)
	_return_commit = ReturnCommit.PUBLISHING
	var summary := "Expedition secured: %d loot stacks" % loot.size() if secured.success else "Storage full: %d loot stacks retained in pending storage" % loot.size()
	notifications.notify_player(candidate.player_id, summary)
	settlement.end_update()
	state.inventory.end_update()
	state.end_item_update()
	adventure_finished.emit(result, summary)
	_return_commit = ReturnCommit.IDLE
	return CommandResult.make(true, summary)

func request_adventure_from_exit(exit_id: StringName, region_id: StringName) -> AdventureContext:
	var exit := ContentRegistry.get_definition(exit_id) as SettlementExitDefinition
	return begin_adventure(exit_id, region_id, exit.entry_point_id) if exit != null else null

func claim_pending_loot() -> CommandResult:
	if not can_mutate_authoritative_state():
		return CommandResult.make(false, "Only the server can claim loot")
	if phase != Phase.SETTLEMENT:
		return CommandResult.make(false, "Pending loot is available in the settlement")
	var result: CommandResult = settlement.claim_pending_loot()
	last_message = "Pending loot claimed" if result.success else result.message
	return result

# Local debug preference. Never restored from a save or accepted over the wire.
var debug_map_warp := false:
	set(enabled):
		debug_map_warp = enabled and can_use_debug()
		debug_map_warp_changed.emit()
	get:
		return debug_map_warp and can_use_debug()

func can_use_debug() -> bool:
	return OS.is_debug_build() and NetworkManager.is_authoritative_simulation()

func debug_travel(destination: StringName) -> bool:
	if not debug_map_warp or not can_mutate_authoritative_state() or not can_replace_gameplay_state():
		return false
	var peer := get_local_peer_id()
	var runtime := get_player_runtime(peer)
	var world := get_local_player_world()
	if world == null or runtime == null or runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE \
			or phase not in [Phase.SETTLEMENT, Phase.ADVENTURE] or world.region_id == destination:
		return false
	if NetworkManager.is_multiplayer_active():
		return NetworkManager.debug_travel_host(destination)
	if destination == PlayerWorldState.SETTLEMENT_WORLD_ID:
		return is_local_player_in_adventure() and NetworkManager.request_return_to_settlement().success
	var region := ContentRegistry.get_definition(destination) as RegionDefinition
	if region == null or region.entry_point_ids.is_empty() or not load(region.scene_path) is PackedScene:
		return false
	var entry := region.entry_point_ids[0]
	var session := adventure.active_session
	if session == null:
		if not is_local_player_in_settlement():
			return false
		return SceneRouter.go_to_adventure(_start_expedition(&"", destination, entry))
	var previous := session.context
	var context := AdventureContext.new(destination, previous.settlement_exit_id, entry, difficulty.id, session_id)
	context.prepared_inventory = previous.prepared_inventory
	var moved := move_player_to_world(peer, PlayerWorldState.WorldKind.ADVENTURE,
			PlayerWorldState.adventure_world_id(destination), destination, entry)
	if not moved.success:
		return false
	session.context = context
	if SceneRouter.go_to_adventure(context):
		return true
	session.context = previous
	move_player_to_world(peer, world.world_kind, world.world_id, world.region_id, world.entry_point_id)
	return false

var debug_ignore_materials := false:
	set(enabled):
		debug_ignore_materials = enabled and can_use_debug()
		crafting_rules_changed.emit()
	get:
		return debug_ignore_materials and can_use_debug()

func debug_adjust_perk_points(delta: int) -> void:
	if not OS.is_debug_build() or not can_mutate_authoritative_state() or not can_replace_gameplay_state():
		return
	var id := get_local_player_id()
	var personal := progression.get_personal_progression(id)
	if personal == null or event_attachment_id(id) == 0:
		return
	var budget := perks().points(personal)
	var change := maxi(delta, -int(budget.available))
	if change == 0:
		return
	personal.perks.debug_point_delta += change
	personal.perks.known_total = budget.total + change
	personal.perks.bump()
	perk_state_changed.emit(id, personal.perks.revision)

func craft(recipe_id: StringName) -> CommandResult:
	return execute_craft_command(recipe_id, get_local_player_id())

func execute_craft_command(recipe_id: StringName, actor_player_id: StringName) -> CommandResult:
	if not can_mutate_authoritative_state():
		return CommandResult.make(false, "Only the server can craft")
	if phase != Phase.SETTLEMENT:
		return CommandResult.make(false, "Crafting requires settlement state")
	var owner := get_player_state_by_player_id(actor_player_id)
	var ignore_cost := debug_ignore_materials and actor_player_id == get_local_player_id()
	var result := _settlement_command_service.try_craft(recipe_id, actor_player_id, owner.inventory if owner != null else null, ignore_cost)
	# Remote crafters receive this text through the settlement command-result RPC.
	notifications.notify_player(actor_player_id, "Crafted %s" % recipe_id if result.success else result.message, false)
	return result

func discover_escape(point_id: StringName, player_id: StringName = LOCAL_EVENT_ACTOR) -> void:
	if not can_mutate_authoritative_state():
		return
	if NetworkManager.is_multiplayer_active():
		var actor_id := get_local_player_id() if player_id == LOCAL_EVENT_ACTOR else player_id
		discover_escape_for_peer(NetworkManager.peer_id_for_player(actor_id), point_id)
		return
	if adventure.active_session != null:
		if adventure.active_session.discover_escape(point_id):
			report_quest_event(QuestObjectiveDefinition.ObjectiveType.DISCOVER_POINT, point_id, 1, player_id)

func discover_escape_for_peer(peer_id: int, point_id: StringName) -> void:
	if not can_mutate_authoritative_state() or not has_player(peer_id):
		return
	var world := get_peer_world(peer_id)
	var session := adventure_session_for_peer(peer_id)
	var runtime := NetworkManager.server_world_runtime(world.world_id) if world != null else null
	var definition := ContentRegistry.get_definition(world.region_id) as RegionDefinition if world != null else null
	if session == null or definition == null or not definition.escape_point_ids.has(point_id) \
			or runtime == null or not runtime.interaction_target(point_id) is EscapePoint2D:
		return
	if session.discover_escape(point_id):
		report_quest_event(QuestObjectiveDefinition.ObjectiveType.DISCOVER_POINT, point_id, 1, get_player_id(peer_id))

func can_upgrade_facility(facility_id: StringName) -> bool:
	if not can_mutate_authoritative_state():
		return false
	var check: CommandResult = ProgressionService.facility_check(facility_id, settlement, progression, ContentRegistry, false, debug_ignore_materials)
	if not check.success:
		last_message = check.message
	return check.success

func upgrade_facility(facility_id: StringName, player_id: StringName = LOCAL_EVENT_ACTOR) -> bool:
	var actor_id := get_local_player_id() if player_id == LOCAL_EVENT_ACTOR else player_id
	return execute_facility_upgrade_command(facility_id, actor_id).success

func execute_facility_upgrade_command(facility_id: StringName, actor_player_id: StringName) -> CommandResult:
	if not can_mutate_authoritative_state():
		return CommandResult.make(false, "Only the server can upgrade facilities")
	if event_attachment_id(actor_player_id) == 0:
		return CommandResult.make(false, "Facility commands require an attached player")
	if phase != Phase.SETTLEMENT:
		return CommandResult.make(false, "Facility upgrades require settlement state")
	var free := debug_ignore_materials and actor_player_id == get_local_player_id()
	var result := _settlement_command_service.try_upgrade_facility(facility_id, actor_player_id, free)
	# The actor gets its command result (remote: the settlement command-result
	# RPC); a successful upgrade is also a shared Settlement event for everyone else.
	publish_after_gameplay_events(func() -> void:
		notifications.notify_player(actor_player_id, result.message, false)
		if result.success:
			notifications.notify_shared(result.message, actor_player_id)
			facility_changed.emit(facility_id, settlement.facility_levels.get(facility_id, 0))
	)
	return result

func make_settlement_snapshot() -> SettlementStateSnapshot:
	return SettlementStateSnapshot.from_state(settlement) if can_mutate_authoritative_state() else null

func make_shared_progression_snapshot() -> SharedProgressionSnapshot:
	return SharedProgressionSnapshot.from_state(progression) if can_mutate_authoritative_state() else null

func make_player_item_snapshot(peer_id: int) -> PlayerItemStateSnapshot:
	if not can_mutate_authoritative_state():
		return null
	var player_id := get_player_id(peer_id)
	var state := get_player(peer_id)
	return PlayerItemStateSnapshot.from_state(player_id, state) if not player_id.is_empty() and state != null else null

func make_player_private_snapshot(peer_id: int) -> PlayerPrivateStateSnapshot:
	if not can_mutate_authoritative_state():
		return null
	var player_id := get_player_id(peer_id)
	var state := get_player(peer_id)
	return PlayerPrivateStateSnapshot.from_state(player_id, state) if not player_id.is_empty() and state != null else null

func apply_player_item_network_snapshot(snapshot: PlayerItemStateSnapshot) -> bool:
	if NetworkManager.is_server() or not NetworkManager.is_session_connected() or snapshot == null \
			or snapshot.owner_player_id != get_local_player_id():
		return false
	var state := get_local_player()
	return state != null and state.apply_item_network_mirror(snapshot)

func apply_player_private_network_snapshot(snapshot: PlayerPrivateStateSnapshot) -> bool:
	if NetworkManager.is_server() or not NetworkManager.is_session_connected() or snapshot == null \
			or snapshot.player_id != get_local_player_id():
		return false
	var state := get_local_player()
	var start := get_start_definition()
	return state != null and state.apply_private_network_mirror(snapshot, start, ContentRegistry)

func execute_equip_command(peer_id: int, instance_id: String) -> CommandResult:
	if not can_mutate_authoritative_state():
		return CommandResult.make(false, "Only the server can equip items")
	return _player_item_command_service.try_equip(get_player(peer_id), instance_id)

func execute_unequip_command(peer_id: int, slot: int) -> CommandResult:
	if not can_mutate_authoritative_state():
		return CommandResult.make(false, "Only the server can unequip items")
	return _player_item_command_service.try_unequip(get_player(peer_id), slot)

func execute_use_item_command(
	peer_id: int,
	item_id: StringName,
	survival_component: SurvivalComponent,
	effect_controller: EffectController
) -> CommandResult:
	if not can_mutate_authoritative_state():
		return CommandResult.make(false, "Only the server can use items")
	var state := get_player(peer_id)
	if state == null:
		return CommandResult.make(false, "Item use requires a known item owner")
	state.begin_item_update()
	var runtime := get_player_runtime(peer_id)
	var result := _player_item_command_service.try_use_item(state, survival_component, effect_controller, item_id,
			runtime.combat if runtime != null else null)
	if result.success:
		report_gameplay_event(GameplayEvent.new(QuestObjectiveDefinition.ObjectiveType.USE_ITEM, get_player_id(peer_id), item_id, 1))
	publish_after_gameplay_events(func() -> void: state.end_item_update())
	return result

func execute_item_transfer_command(
	peer_id: int,
	direction: int,
	item_id: StringName,
	instance_id: String,
	amount: int
) -> CommandResult:
	if not can_mutate_authoritative_state():
		return CommandResult.make(false, "Only the server can transfer items")
	return _player_item_command_service.try_transfer(
		get_player(peer_id), settlement, direction, item_id, instance_id, amount
	)

func execute_slot_command(peer_id: int, command: Dictionary) -> CommandResult:
	if not can_mutate_authoritative_state() or NetworkManager.is_host_restoring() or session_id.is_empty():
		return CommandResult.make(false, "Inventory slot commands are unavailable")
	if not PlayerItemCommandService.valid_slot_command(command):
		return CommandResult.make(false, "Malformed inventory slot command")
	var player_id := get_player_id(peer_id)
	if player_id.is_empty() or StringName(command.owner_player_id) != player_id or command.session_id != session_id:
		return CommandResult.make(false, "Invalid slot command owner or session")
	var world := get_peer_world(peer_id)
	if world == null or world.world_id != StringName(command.world_id) or world.revision != command.world_revision:
		return CommandResult.make(false, "Stale inventory command world")
	if NetworkManager.is_multiplayer_active():
		var ready := NetworkManager._validate_authoritative_world_interaction(peer_id)
		if not ready.success:
			return ready
	var runtime := get_player_runtime(peer_id)
	var actor := NetworkManager.authoritative_actor(peer_id)
	if runtime == null or runtime.life_phase != PlayerRuntimeState.LifePhase.ALIVE or actor == null or actor.is_death_handled() or not actor.is_simulation_authority() or actor.world_id != world.world_id:
		return CommandResult.make(false, "Inventory slot commands require a live authoritative actor")
	if actor.hurt.is_active() or actor.dodge.is_active() or actor.return_channel > 0.0:
		return CommandResult.make(false, "Player is busy")
	var player := get_player(peer_id)
	if PlayerItemCommandService.storage_action(command.action):
		var chest := actor.get_parent().get_node_or_null("storage_chest") as InteractionTarget
		if not is_peer_in_settlement(peer_id) or chest == null or not chest.enabled or not chest.is_in_range(actor):
			return CommandResult.make(false, "HUD_STORAGE_RANGE")
		return _player_item_command_service.try_storage_command(player, settlement, command)
	if command.action != PlayerItemCommandService.SlotAction.DROP:
		return _player_item_command_service.try_slot_command(player, command)
	if world.world_kind == PlayerWorldState.WorldKind.ADVENTURE:
		var adventure_session := adventure_session_for_world(world.world_id)
		if adventure_session == null or adventure_session.get_player_adventure(peer_id) == null:
			return CommandResult.make(false, "Item drops require an active field")
	if actor.is_queued_for_deletion() or actor.player_state() != player:
		return CommandResult.make(false, "Item drops require the current authoritative actor")
	var manager := actor.get_parent().get_node_or_null("LootSpawnManager") as LootSpawnManager
	if manager == null or manager.world_id != world.world_id or (NetworkManager.is_multiplayer_active() and not manager.authoritative_runtime):
		return CommandResult.make(false, "Item drops require an active field")
	return _player_item_command_service.try_slot_command(
		player, command, manager, actor.item_drop_point.global_position, actor.item_throw_origin(), actor.movement.depth
	)

func apply_settlement_network_snapshot(snapshot: SettlementStateSnapshot) -> bool:
	if not NetworkManager.is_session_connected() or NetworkManager.is_server() or snapshot == null:
		return false
	var previous_facilities := settlement.facility_levels.duplicate()
	var previous_residents := settlement.resident_states.duplicate()
	if not settlement.apply_network_mirror(snapshot):
		return false
	for facility_id in settlement.facility_levels:
		if previous_facilities.get(facility_id, -1) != settlement.facility_levels[facility_id]:
			facility_changed.emit(facility_id, settlement.facility_levels[facility_id])
	for facility_id in previous_facilities:
		if not settlement.facility_levels.has(facility_id):
			facility_changed.emit(facility_id, 0)
	for resident_id in settlement.resident_states:
		var before: ResidentState = previous_residents.get(resident_id)
		var after: ResidentState = settlement.resident_states[resident_id]
		if before == null or before.unlocked != after.unlocked or before.current_state != after.current_state:
			resident_changed.emit(resident_id)
	for resident_id in previous_residents:
		if not settlement.resident_states.has(resident_id):
			resident_changed.emit(resident_id)
	return true

func apply_shared_progression_network_snapshot(snapshot: SharedProgressionSnapshot) -> bool:
	return not NetworkManager.is_server() \
		and NetworkManager.is_session_connected() \
		and progression.apply_shared_network_mirror(snapshot)

func export_state() -> Dictionary:
	# Legacy flat v1-v3 representation retained for migration fixture tests.
	# Production saves use export_persistent_state() exclusively.
	if not can_read_committed_gameplay_state() or progression.has_v5_export_blockers():
		return {}
	# The flat format has no cooldowns. Refuse instead of keeping a skill effect
	# while silently dropping the cooldown that limits its reuse.
	if not player.skills.active_skill_ids().is_empty():
		return {}
	var result: Dictionary = {"session_id": session_id, "play_time_seconds": play_time_seconds}
	result.merge(player.to_save_dict())
	result.merge(settlement.to_save_dict())
	result.merge(progression.to_save_dict())
	result.merge(difficulty.to_save_dict())
	result.merge(adventure.to_save_dict())
	return result

# Save v8 boundary (v6, v7 skill cooldowns, v8 perk ranks). Network peer IDs and runtime attachment state are
# intentionally absent; every canonical attached or detached player is keyed by
# the persistent logical player ID. Quest run history, reports, archived records
# and achievements are all representable, so nothing is refused for its shape;
# only an event still being applied blocks the export.
func export_persistent_state() -> Dictionary:
	if not can_read_committed_gameplay_state():
		return {}
	var saved_players: Dictionary = {}
	for player_id in persistent_player_ids():
		var state: PlayerState = _player_states_by_id[player_id]
		var player_state := state.to_save_dict(true)
		player_state[SkillHotbar.FIELD] = state.hotbar.to_array()
		player_state[SkillCooldownSaveCodec.FIELD] = SkillCooldownSaveCodec.to_save(state.skills)
		var personal := progression.personal_to_save_dict_v6(player_id)
		var personal_state := progression.get_personal_progression(player_id)
		personal[PerkSaveCodec.FIELD] = PerkSaveCodec.to_save(perks().persistable_ranks(personal_state))
		saved_players[String(player_id)] = {
			"player_state": player_state,
			"personal_progression": personal,
		}
	return {
		"shared": {
			"session": {
				"session_id": session_id,
				"play_time_seconds": play_time_seconds,
			},
			"settlement": settlement.to_save_dict(true),
			"progression": progression.to_save_dict_v6(),
			"difficulty": difficulty.to_save_dict(),
			# Active expeditions are never resumed, but persistent recovery drops
			# remain part of the shared session domain.
			"adventure": adventure.to_save_dict(),
		},
		"players": saved_players,
	}

func to_network_snapshot(protocol_version: int) -> Dictionary:
	var peer_ids: Array[int] = []
	peer_ids.assign(players.keys())
	peer_ids.sort()
	var identities: Array[Dictionary] = []
	for peer_id in peer_ids:
		var player_id := get_player_id(peer_id)
		if not player_id.is_empty():
			identities.append(PlayerIdentityRecord.new(peer_id, player_id).to_payload())
	return {
		"protocol_version": protocol_version,
		"play_time_seconds": play_time_seconds,
		"session_id": session_id,
		"phase": int(_phase),
		"difficulty_id": String(difficulty.id),
		"players": identities,
	}

func apply_network_snapshot(snapshot: NetworkSessionSnapshot) -> bool:
	if not can_replace_gameplay_state():
		last_network_snapshot_error = "Cannot replace session during gameplay event delivery"
		return false
	last_network_snapshot_error = _network_snapshot_issue(snapshot)
	if not last_network_snapshot_error.is_empty():
		return false
	var start := get_start_definition(false)
	_clear_player_state_registry()
	settlement.reset(start, ContentRegistry)
	progression.reset(start)
	# Revision zero is a valid authoritative initial snapshot. A newly joined
	# client starts below it so the first full mirror is accepted.
	settlement.revision = -1
	progression.shared_revision = -1
	difficulty.reset(start)
	adventure.reset()
	for peer_id in snapshot.player_ids:
		attach_player(peer_id, get_player_id(peer_id))
	_create_quest_system()
	if get_local_player() == null:
		last_network_snapshot_error = "Local player attachment failed"
		return false
	if not difficulty.set_id(snapshot.difficulty_id, ContentRegistry):
		last_network_snapshot_error = "Unknown difficulty: %s" % snapshot.difficulty_id
		return false
	session_id = snapshot.session_id
	get_local_player().hotbar.client_preferences(get_local_player_id(), session_id, false)
	play_time_seconds = 0.0
	_client_visual_seconds = snapshot.play_time_seconds
	_phase = snapshot.phase as Phase
	_connect_model_signals()
	phase_changed.emit()
	# A newly joined session (including a reconnect under another identity)
	# never shows status text from the previous connection.
	notifications.clear_local()
	session_reset.emit()
	return true

## Validate dependencies and identities before retiring any existing models.
## Failure details survive until NetworkManager copies them to its UI error.
func _network_snapshot_issue(snapshot: NetworkSessionSnapshot) -> String:
	if NetworkManager.is_server():
		return "A server cannot apply a client session snapshot"
	if snapshot == null:
		return "Missing multiplayer session snapshot"
	if not snapshot.error_message.is_empty():
		return snapshot.error_message
	if snapshot.phase < Phase.MENU or snapshot.phase > Phase.RESPAWNING:
		return "Invalid multiplayer phase: %d" % snapshot.phase
	var start_resource := ContentRegistry.get_definition(DEFAULT_START_ID)
	if start_resource == null:
		return "Missing GameStartDefinition: %s" % DEFAULT_START_ID
	if not start_resource is GameStartDefinition:
		return "Invalid GameStartDefinition type: %s" % DEFAULT_START_ID
	if not ContentRegistry.get_definition(snapshot.difficulty_id) is DifficultyDefinition:
		return "Unknown difficulty: %s" % snapshot.difficulty_id
	var errors := (start_resource as GameStartDefinition).validate_definition(ContentRegistry)
	if not errors.is_empty():
		return "Invalid GameStartDefinition %s: %s" % [DEFAULT_START_ID, "; ".join(errors)]
	var content_errors := ContentRegistry.validate_all()
	if not content_errors.is_empty():
		return "Content validation failed: %s" % "; ".join(content_errors)
	if not snapshot.player_ids.has(get_local_peer_id()):
		return "Server omitted the local player"
	var identities: Array[StringName] = []
	for peer_id in snapshot.player_ids:
		var player_id := NetworkManager.player_id_for_peer(peer_id)
		if not LocalPlayerProfile.is_valid_player_id(player_id) or identities.has(player_id):
			return "Invalid multiplayer identity mapping for peer %d" % peer_id
		identities.append(player_id)
	return ""

func reset_to_offline_local_player(previous_local_peer_id: int) -> void:
	if not can_replace_gameplay_state():
		return
	# Leaving a multiplayer session retires every notification that belonged to it.
	notifications.clear_local()
	var retained_state := get_player(previous_local_peer_id)
	if retained_state == null:
		retained_state = get_player(LOCAL_SINGLEPLAYER_PEER_ID)
	var retired_peer_ids: Array[int] = []
	retired_peer_ids.assign(players.keys())
	_clear_player_state_registry()
	# Session participation and unsecured loot are retired, while the existing
	# local PlayerState, persistent drop records, Save and Profile stay intact.
	adventure.active_session = null
	last_network_snapshot_error = ""
	if retained_state == null:
		retained_state = _create_player_state()
		var start := get_start_definition(false)
		if start != null:
			retained_state.reset(start, ContentRegistry, NetworkManager.is_authoritative_simulation())
	_add_player_state(LOCAL_SINGLEPLAYER_PEER_ID, NetworkManager.local_profile_player_id(), retained_state)
	progression.personal_progression.clear()
	progression.ensure_personal_progression(get_local_player_id())
	# The ended session's perks leave with its progression.
	apply_perks(get_local_player_id())
	retained_state.effects.paused = false
	session_id = ""
	play_time_seconds = 0.0
	_phase = Phase.MENU
	_create_quest_system()
	_connect_model_signals()
	for peer_id in retired_peer_ids:
		if previous_local_peer_id != LOCAL_SINGLEPLAYER_PEER_ID or peer_id != LOCAL_SINGLEPLAYER_PEER_ID:
			player_unregistered.emit(peer_id)
	phase_changed.emit()

# Startup recovery commits profile persistence first, then calls this explicit
# lifecycle step. It creates a fresh menu-domain state and never applies the
# Save snapshot that was staged only to validate the recovered identity.
func activate_offline_local_identity() -> bool:
	if not can_replace_gameplay_state():
		last_message = "Cannot replace session during gameplay event delivery"
		return false
	if NetworkManager.is_multiplayer_active() or not NetworkManager.has_valid_local_profile():
		last_message = "Cannot activate the offline local identity"
		return false
	var player_id := NetworkManager.local_profile_player_id()
	var start := get_start_definition()
	if player_id.is_empty() or start == null:
		last_message = "Cannot activate the offline local identity"
		return false
	_clear_player_state_registry()
	_create_models()
	if players.size() != 1 or get_local_player() == null or get_local_player_id() != player_id:
		last_message = "Offline local identity activation failed"
		return false
	_reset_states(start)
	session_id = ""
	play_time_seconds = 0.0
	_phase = Phase.MENU
	_create_quest_system()
	_connect_model_signals()
	phase_changed.emit()
	session_reset.emit()
	last_message = "Local player identity activated"
	return true

func restore_state(data: Dictionary) -> PackedStringArray:
	# Legacy flat v1-v3 staging facade retained for migration/restore tests only.
	# Production file loading always migrates to Save v5 and uses the persistent
	# snapshot path below.
	if not can_replace_gameplay_state():
		return PackedStringArray(["Cannot restore during gameplay event delivery"])
	if not can_mutate_authoritative_state():
		return PackedStringArray(["Only the server can restore session state"])
	if adventure.active_session != null or phase == Phase.RESPAWNING:
		return PackedStringArray(["Restore unavailable during expedition or respawn"])
	var snapshot: SessionSnapshot = prepare_restore(data)
	if not snapshot.fatal_error.is_empty():
		return PackedStringArray([snapshot.fatal_error])
	apply_snapshot(snapshot)
	return snapshot.warnings

func prepare_restore(data: Dictionary) -> SessionSnapshot:
	# Legacy flat v1-v3 staging retained for migration fixture tests.
	var start: GameStartDefinition = get_start_definition()
	if start == null:
		var failed := SessionSnapshot.new()
		failed.fatal_error = "Invalid start configuration"
		return failed
	return SessionSnapshot.build(data, start, ContentRegistry)

func prepare_persistent_restore(data: Dictionary, selected_player_id: StringName = &"", legacy_repairs: bool = false) -> SessionSnapshot:
	var start: GameStartDefinition = get_start_definition()
	if start == null:
		var failed := SessionSnapshot.new()
		failed.fatal_error = "Invalid start configuration"
		return failed
	var local_player_id := selected_player_id
	if local_player_id.is_empty():
		local_player_id = NetworkManager.local_profile_player_id()
	return SessionSnapshot.build_persistent(
		data, start, ContentRegistry, local_player_id, legacy_repairs
	)

func apply_snapshot(snapshot: SessionSnapshot) -> void:
	# Applies only a legacy flat snapshot prepared by prepare_restore().
	if not can_replace_gameplay_state() or adventure.active_session != null or phase == Phase.RESPAWNING or not snapshot.fatal_error.is_empty():
		return
	_clear_player_state_registry()
	_disconnect_shared_model_signals()
	snapshot.player.set_item_mutation_guard(Callable(self, "can_mutate_authoritative_state"))
	_add_player_state(get_local_peer_id(), get_local_player_id(), snapshot.player)
	settlement = snapshot.settlement
	settlement.set_mutation_guard(Callable(self, "can_mutate_authoritative_state"))
	progression = snapshot.progression
	progression.set_mutation_guard(Callable(self, "can_mutate_authoritative_state"))
	difficulty = snapshot.difficulty
	adventure = snapshot.adventure
	_create_quest_system()
	_quest_system.reconcile_loaded_goals()
	progression.ensure_personal_progression(get_local_player_id())
	session_id = snapshot.session_id
	play_time_seconds = snapshot.play_time_seconds
	_connect_model_signals()
	set_phase(Phase.SETTLEMENT)
	session_reset.emit()

func apply_persistent_snapshot(snapshot: SessionSnapshot) -> bool:
	if not can_replace_gameplay_state() or adventure.active_session != null or phase == Phase.RESPAWNING \
			or snapshot == null or not snapshot.fatal_error.is_empty() \
			or snapshot.player == null or snapshot.players_by_id.is_empty():
		return false
	_clear_player_state_registry()
	_disconnect_shared_model_signals()
	settlement = snapshot.settlement
	settlement.set_mutation_guard(Callable(self, "can_mutate_authoritative_state"))
	progression = snapshot.progression
	progression.set_mutation_guard(Callable(self, "can_mutate_authoritative_state"))
	difficulty = snapshot.difficulty
	adventure = snapshot.adventure
	for player_id in snapshot.players_by_id:
		var state: PlayerState = snapshot.players_by_id[player_id]
		# Prepared saves have already passed global instance validation. Assign
		# any legacy carried identities before installing the authority guard.
		state.inventory.enable_equipment_id_assignment()
		state.set_item_mutation_guard(Callable(self, "can_mutate_authoritative_state"))
		state.effects.paused = true
		_player_states_by_id[player_id] = state
		_ensure_player_world_state(player_id)
		# Loaded ranks are on the stats before any runtime fills stamina.
		apply_perks(player_id)
	var local_peer_id := get_local_peer_id()
	_add_player_state(local_peer_id, snapshot.local_player_id, snapshot.player)
	snapshot.player.effects.paused = false
	progression.ensure_personal_progression(snapshot.local_player_id)
	session_id = snapshot.session_id
	play_time_seconds = snapshot.play_time_seconds
	_create_quest_system()
	_quest_system.reconcile_loaded_goals()
	_reevaluate_saved_achievements()
	_connect_model_signals()
	# Installing an already validated detached snapshot is a lifecycle swap, not
	# a gameplay command. Saved Host performs it while HOSTING_RESTORING has no
	# gameplay authority; finalize_host_restore() is the authority boundary.
	_phase = Phase.SETTLEMENT
	phase_changed.emit()
	session_reset.emit()
	return true
