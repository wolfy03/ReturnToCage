class_name ParkNet
extends Node
## Shared park over ENet. One player hosts and decides everything; up to three
## guests send commands and wishes. It has its own MultiplayerAPI below ParkApp,
## so NetworkManager and the 2.5D game never see these peers.

signal opened                          ## this guest may enter: app.enter(...)
signal closed(reason: String)          ## translation key
signal roster_changed

enum Role { OFF, HOST, GUEST }
const VERSION := 1
const PORT := 7790
const MAX_PLAYERS := 4
const JOIN_SECONDS := 10.0
const VIEW_EVERY := 2                  ## physics ticks between views
const SIGHT := 85.0                    ## foes farther away are not sent
const REPEAT := 4                      ## commands per packet, so a lost one costs nothing

var role := Role.OFF
var slot := 0
var state: ParkState                   ## the park a guest was given
var roster: Array[int] = []
var world: ParkWorld
var drift := 0.0                       ## last gap between this guest and the host's word
var turned_away := 0                   ## players this host refused
var lossy := 0.0                       ## share of command packets a test throws away
var _api: SceneMultiplayer
var _peers: Dictionary[int, Dictionary] = {}   ## peer id -> {slot, ready, since}
var _layout: ParkLayout
var _ticks := 0
var _dirty := false
var _recent: Array[ParkCommand] = []
var _trail: Dictionary[int, Vector3] = {}
var _waiting := 0.0
var _acked := 0

func _ready() -> void:
	name = "Net"

func _exit_tree() -> void:
	close()

func is_guest() -> bool:
	return role == Role.GUEST

func _open(peer: ENetMultiplayerPeer) -> void:
	_api = SceneMultiplayer.new()
	_api.server_relay = false
	get_tree().set_multiplayer(_api, get_parent().get_path())
	_api.multiplayer_peer = peer
	_api.peer_disconnected.connect(_on_gone)
	_api.connected_to_server.connect(_on_connected)
	_api.connection_failed.connect(_end.bind("PARK_NET_FAILED"))
	_api.server_disconnected.connect(_end.bind("PARK_NET_HOST_LEFT"))

func host(port: int = PORT) -> bool:
	close()
	var peer := ENetMultiplayerPeer.new()
	# Spare seats let a fifth player be told that the park is full.
	if peer.create_server(port, MAX_PLAYERS + 2) != OK:
		return false
	_open(peer)
	_api.peer_connected.connect(func(id: int) -> void: _peers[id] = {"slot": -1, "ready": false, "since": 0.0})
	role = Role.HOST
	slot = 0
	roster = [0]
	return true

func join(address: String, layout: ParkLayout) -> bool:
	close()
	var port := PORT
	address = address.strip_edges()
	if address.count(":") == 1:
		if not address.get_slice(":", 1).is_valid_int():
			return false
		port = int(address.get_slice(":", 1))
		address = address.get_slice(":", 0)
	if address.is_empty() or port < 1 or port > 65535:
		return false
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(address, port) != OK:
		return false
	_layout = layout
	_waiting = JOIN_SECONDS
	_open(peer)
	role = Role.GUEST
	return true

func close() -> void:
	role = Role.OFF
	world = null
	state = null
	_peers.clear()
	_recent.clear()
	_trail.clear()
	roster.clear()
	_waiting = 0.0
	_acked = 0
	if _api != null:
		var api := _api
		_api = null
		api.multiplayer_peer.close()
		api.multiplayer_peer = null
		if is_inside_tree():
			get_tree().set_multiplayer(null, get_parent().get_path())

func _end(reason: String) -> void:
	if role != Role.OFF:
		# The API may still be inside its own poll.
		(func() -> void:
			if role != Role.OFF:
				close()
				closed.emit(reason)).call_deferred()

## The world this player walks in; both sides call it once it stands.
func attach(p_world: ParkWorld) -> void:
	world = p_world
	if role == Role.HOST:
		var mark := func() -> void: _dirty = true
		for news: Signal in [world.state.items_changed, world.state.tools_changed, world.state.quests_changed, world.state.acorns_changed, world.state.kills_changed]:
			news.connect(mark)
		world.state.structure_added.connect(func(record: Dictionary) -> void: _tell(_raised.bind(record)))
		world.state.structure_removed.connect(func(id: int) -> void: _tell(_razed.bind(id)))
		var wilds := world.wilds
		wilds.foe_hit.connect(func(index: int, amount: float, at: Vector3, fell: bool) -> void: _tell(_foe_hit.bind(index, amount, at, fell)))
		wilds.hero_hit.connect(func(who: int, amount: float, push: Vector3, slow: float) -> void: _tell(_hero_hit.bind(who, amount, push, slow)))
		wilds.hero_fell.connect(func(who: int) -> void: _tell(_hero_fell.bind(who)))
		wilds.hero_woke.connect(func(who: int, at: Vector3) -> void: _tell(_hero_woke.bind(who, at)))
		wilds.threw.connect(func(kind: StringName, from: Vector3, speed: Vector3) -> void: _tell(_threw.bind(kind, from, speed)))
		wilds.looted.connect(func(kind: StringName) -> void: _tell(_looted.bind(kind)))
	elif role == Role.GUEST:
		world.hero.stepped.connect(_send_command)
		for other in roster:
			if other != slot:
				world.add_hero(other, ParkHero.Role.PUPPET)
		_ready_to_play.rpc_id(1)

func _ready_peers() -> Array[int]:
	return _peers.keys().filter(func(id: int) -> bool: return _peers[id].ready)

## Calls a bound rpc method for every guest that is in the park.
func _tell(message: Callable) -> void:
	for id in _ready_peers():
		message.rpc_id(id)

# ---------------------------------------------------------------- joining

func _on_connected() -> void:
	_hello.rpc_id(1, VERSION, _layout.stamp())

@rpc("any_peer", "reliable")
func _hello(version: int, stamp: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if role != Role.HOST or not _peers.has(id) or _peers[id].slot >= 0:
		return
	var free := range(1, MAX_PLAYERS).filter(func(s: int) -> bool: return not _peers.values().any(func(p: Dictionary) -> bool: return p.slot == s))
	var refusal := ""
	if version != VERSION or world == null or stamp != world.layout.stamp():
		refusal = "PARK_NET_VERSION"
	elif free.is_empty():
		refusal = "PARK_NET_FULL"
	if not refusal.is_empty():
		turned_away += 1
		_refuse.rpc_id(id, refusal)
		_peers[id].since = JOIN_SECONDS - 1.0       # leaves on its own, or is dropped
		return
	_peers[id].slot = free[0]
	_welcome.rpc_id(id, free[0], world.state.to_guest(), roster)

@rpc("authority", "reliable")
func _refuse(reason: String) -> void:
	_end(reason if reason in ["PARK_NET_VERSION", "PARK_NET_FULL"] else "PARK_NET_FAILED")

@rpc("authority", "reliable")
func _welcome(p_slot: int, park: Dictionary, others: Array) -> void:
	if role != Role.GUEST or state != null:
		return
	state = ParkState.from_host(park, _layout)
	if state == null or p_slot < 1 or p_slot >= MAX_PLAYERS:
		_end("PARK_NET_VERSION")
		return
	slot = p_slot
	roster.assign(others)
	roster.append(slot)
	_waiting = 0.0
	opened.emit()

@rpc("any_peer", "reliable")
func _ready_to_play() -> void:
	var id := multiplayer.get_remote_sender_id()
	if role != Role.HOST or not _peers.has(id) or _peers[id].slot < 0 or _peers[id].ready:
		return
	var who: int = _peers[id].slot
	world.add_hero(who, ParkHero.Role.GUEST)
	_peers[id].ready = true
	roster.append(who)
	_tell(_everyone.bind(roster))
	# Whatever happened between the welcome and now.
	_changes.rpc_id(id, world.state.changes())
	_pieces.rpc_id(id, world.state.structures)
	roster_changed.emit()

## The whole list each time: two guests who join at once must learn of each
## other whichever of them is ready first.
@rpc("authority", "reliable")
func _everyone(slots: Array) -> void:
	if world == null:
		return
	for who: int in world.heroes.keys():
		if who != slot and who not in slots:
			world.remove_hero(who)
	for who: Variant in slots:
		if who is int and who >= 0 and who < MAX_PLAYERS and not world.heroes.has(who):
			world.add_hero(who, ParkHero.Role.PUPPET)
	roster.assign(world.heroes.keys())
	roster_changed.emit()

func _on_gone(id: int) -> void:
	if role != Role.HOST or not _peers.has(id):
		return
	var peer := _peers[id]
	_peers.erase(id)
	if peer.ready:
		roster.erase(peer.slot)
		world.remove_hero(peer.slot)
		_tell(_everyone.bind(roster))
		roster_changed.emit()

# --------------------------------------------------------------- movement

func _send_command(command: ParkCommand) -> void:
	if world == null:            # left during this very frame
		return
	_recent.append(command)
	if _recent.size() > REPEAT:
		_recent.pop_front()
	_trail[command.seq] = world.hero.global_position
	_trail.erase(command.seq - 240)
	var data := PackedFloat32Array()
	for recent in _recent:
		recent.pack(data)
	if lossy <= 0.0 or randf() >= lossy:
		_commands.rpc_id(1, data)

@rpc("any_peer", "unreliable_ordered", "call_remote", 1)
func _commands(data: PackedFloat32Array) -> void:
	var peer: Dictionary = _peers.get(multiplayer.get_remote_sender_id(), {})
	if role == Role.HOST and peer.get("ready", false):
		(world.heroes[peer.slot] as ParkHero).receive(ParkCommand.unpack(data))

func _physics_process(delta: float) -> void:
	if role == Role.GUEST and _waiting > 0.0:
		_waiting -= delta
		if _waiting <= 0.0:
			_end("PARK_NET_FAILED")
	if role != Role.HOST:
		return
	for id: int in _peers.keys():
		if not _peers[id].ready:
			_peers[id].since += delta
			if _peers[id].since > JOIN_SECONDS:
				_peers.erase(id)
				_api.disconnect_peer(id)
	if world == null:
		return
	_ticks += 1
	if _dirty:
		_dirty = false
		_tell(_changes.bind(world.state.changes()))
	if _ticks % VIEW_EVERY != 0:
		return
	var heroes := PackedFloat32Array()
	for hero: ParkHero in world.heroes.values():
		heroes.append_array(hero.view())
	for id in _ready_peers():
		var hero: ParkHero = world.heroes[_peers[id].slot]
		var foes := PackedFloat32Array()
		for foe in world.wilds.foes:
			if foe.global_position.distance_to(hero.global_position) < SIGHT:
				foes.append_array(foe.view())
		_view.rpc_id(id, hero.last_seq, heroes, foes)

@rpc("authority", "unreliable_ordered", "call_remote", 2)
func _view(ack: int, heroes: PackedFloat32Array, foes: PackedFloat32Array) -> void:
	if world == null or heroes.size() % ParkHero.VIEW_FIELDS != 0 or foes.size() % ParkFoe.VIEW_FIELDS != 0:
		return
	for i in range(0, heroes.size(), ParkHero.VIEW_FIELDS):
		var who := int(heroes[i])
		if who == slot:
			if ack > _acked and _trail.has(ack):
				_acked = ack
				drift = Vector3(heroes[i + 1], heroes[i + 2], heroes[i + 3]).distance_to(_trail[ack])
				var moved := world.hero.agree(heroes, i, _trail[ack])
				if moved != Vector3.ZERO:
					for seq in _trail:
						_trail[seq] += moved
		elif world.heroes.has(who):
			world.heroes[who].follow_view(heroes, i)
	for i in range(0, foes.size(), ParkFoe.VIEW_FIELDS):
		if int(foes[i]) < world.wilds.foes.size():
			world.wilds.foes[int(foes[i])].follow_view(foes, i, VIEW_EVERY / float(Engine.physics_ticks_per_second))

# ----------------------------------------------------------------- wishes

## A guest asks; the answer arrives as ParkWorld.answered.
func ask(command: StringName, args: Array) -> void:
	_ask.rpc_id(1, command, args)

@rpc("any_peer", "reliable")
func _ask(command: StringName, args: Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	if role != Role.HOST or not _peers.get(id, {}).get("ready", false):
		return
	_answer.rpc_id(id, command, args, world.execute(_peers[id].slot, command, args))

@rpc("authority", "reliable")
func _answer(command: StringName, args: Array, answer: Dictionary) -> void:
	if world != null and answer.get("ok") is bool:
		world.answered.emit(command, args, answer)

# ------------------------------------------------------------------- news

@rpc("authority", "reliable")
func _changes(news: Dictionary) -> void:
	if world != null and not world.state.follow(news):
		push_error("The host sent a park this version cannot read")

@rpc("authority", "reliable")
func _pieces(records: Array) -> void:
	if world == null:
		return
	var known := world.state.structures.map(func(r: Dictionary) -> int: return r.id)
	var sent := records.map(func(r: Dictionary) -> int: return r.id)
	for id: int in known:
		if id not in sent:
			world.state.forget_piece(id)
	for record: Dictionary in records:
		if record.id not in known:
			world.state.follow_piece(record)

@rpc("authority", "reliable")
func _raised(record: Dictionary) -> void:
	if world != null:
		world.state.follow_piece(record)

@rpc("authority", "reliable")
func _razed(id: int) -> void:
	if world != null:
		world.state.forget_piece(id)

@rpc("authority", "reliable")
func _foe_hit(index: int, amount: float, at: Vector3, fell: bool) -> void:
	if world != null and index >= 0 and index < world.wilds.foes.size():
		world.wilds.foe_hit.emit(index, amount, at, fell)

@rpc("authority", "reliable")
func _hero_hit(who: int, amount: float, push: Vector3, slow: float) -> void:
	if world == null:
		return
	if who == slot:
		world.hero.suffer(push, slow)
	world.wilds.hero_hit.emit(who, amount, push, slow)

@rpc("authority", "reliable")
func _hero_fell(who: int) -> void:
	if world == null:
		return
	if who == slot:
		world.hero.fight.faint()
	world.wilds.hero_fell.emit(who)

@rpc("authority", "reliable")
func _hero_woke(who: int, at: Vector3) -> void:
	if world == null:
		return
	if who == slot:
		world.hero.wake(at)
		_trail.clear()
	world.wilds.hero_woke.emit(who, at)

@rpc("authority", "reliable")
func _threw(kind: StringName, from: Vector3, speed: Vector3) -> void:
	if world != null and kind in [&"web", &"pebble"]:
		world.wilds.show_shot(kind, from, speed)

@rpc("authority", "reliable")
func _looted(kind: StringName) -> void:
	if world != null and ParkRules.FOES.has(kind):
		world.wilds.looted.emit(kind)

## Addresses friends on the same network can type.
static func addresses() -> PackedStringArray:
	var list := PackedStringArray()
	for address in IP.get_local_addresses():
		if address.count(".") == 3 and not address.begins_with("127.") and not address.begins_with("169.254."):
			list.append(address)
	return list
