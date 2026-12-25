extends "res://tests/cage_smoke.gd"
## Two real-time instances, separate test profiles. The host sets a known
## deficit on the guest after initial synchronization, then checks the result.
const PORT := 25674

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	var hosting := "--host" in OS.get_cmdline_user_args()
	if hosting:
		boot._host_game(PORT)
		await _check_host()
	else:
		boot._join_game("127.0.0.1",PORT)
		await _check_guest()
	print("CAGE RECOVERY NETWORK failures=",failures)
	NetworkManager.leave_game()
	await frames(10)
	get_tree().quit(0 if failures==0 else 1)

func _check_host() -> void:
	for i in 900:
		var peers := NetworkManager.replication_ready_remote_peer_ids()
		if peers.size()==1:
			actor = NetworkManager.authoritative_actor(peers.front())
			if actor!=null: break
		await frames(1)
	check(actor!=null,"guest connected")
	if actor==null: return
	actor.survival.drain_paused = true
	actor.survival.set_values(35,45)
	actor.player_state().set_health(55)
	actor.global_position = Vector2(GroundSpace.HOUSE_X,517)
	actor.movement.depth = -96
	for i in 960:
		if not is_instance_valid(actor):
			check(false,"guest disconnected before recovery completed")
			return
		if actor.survival.thirst==75: break
		await frames(1)
	check(actor.health.current_health==65 and actor.survival.hunger==65,"server verified guest sleep and bites")
	check(actor.survival.thirst==75 and GameSession.player.health==100 and GameSession.player.survival.hunger>90 and GameSession.player.survival.thirst>90,"guest drank and host unaffected")
	await frames(90)

func _check_guest() -> void:
	for i in 600:
		actor = get_tree().get_first_node_in_group(&"local_player")
		if actor!=null and actor.interaction.current_target!=null and actor.interaction.current_target.name=="cage_door" and GameSession.player.health==55:
			break
		await frames(1)
	check(actor!=null and GameSession.player.health==55,"received starting deficit")
	if actor==null: return
	world = actor.get_parent()
	await _key(KEY_E)
	var room = world.get_node_or_null("CageRoom")
	check(room!=null,"guest entered the cage")
	if room==null: return
	# Keep this fixture purely in memory.
	room.layout = CageLayout.new()
	room.layout.grant("bed")
	room.layout.grant("dish")
	room.layout.grant("waterer")
	room.layout.place(CageLayout.piece("bed",3,4),-1,room.feet)
	room.layout.place(CageLayout.piece("dish",10,4),-1,room.feet)
	room.layout.place(CageLayout.piece("waterer",12,4),-1,room.feet)
	room._refresh_models()
	room.feet = Vector2(4,6.5)
	room._find_targets()
	await _key(KEY_E)
	await frames(136)
	check(GameSession.player.health==65,"guest received two sleep ticks")
	await _key(KEY_E)
	room.feet = Vector2(10.5,5.5)
	room._find_targets()
	await _key(KEY_E)
	await frames(22)
	check(GameSession.player.survival.hunger==35,"owner hunger synchronized before eating")
	await frames(195)
	check(GameSession.player.survival.hunger==65 and actor.survival.hunger==65,"all bites mirrored to owner")
	room.feet = Vector2(13,5.5)
	room._find_targets()
	await _key(KEY_E)
	await frames(22)
	check(GameSession.player.survival.thirst==45,"owner thirst synchronized before drinking")
	await frames(195)
	check(GameSession.player.survival.thirst==75 and actor.survival.thirst==75 and actor.survival.hunger==65,"three sips mirrored independently of hunger")
	await _key(KEY_ESCAPE)
