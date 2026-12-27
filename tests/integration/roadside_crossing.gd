extends Node
## Split-world probes exercise the sewer. Stage each traveler at the real
## roadside passage once per arrival and let the owner request the passage.
var _sent: Dictionary[int, int] = {}

func _ready() -> void:
	name = "RoadsideCrossing"

func _process(_delta: float) -> void:
	if not NetworkManager.is_host_session_ready():
		return
	for peer: int in NetworkManager.players:
		var world := GameSession.get_peer_world(peer)
		if world == null or world.region_id not in ExpeditionRoute.ROADS or not NetworkManager.is_peer_world_ready(peer):
			continue
		if _sent.get(peer, -1) == world.revision:
			continue
		var actor := NetworkManager.authoritative_actor(peer)
		if actor == null:
			continue
		_sent[peer] = world.revision
		var passage := ExpeditionRoute.forward_passage(world.region_id)
		actor.global_position = (actor.get_parent().get_node(NodePath(passage)) as InteractionTarget).global_position
		actor.velocity = Vector2.ZERO
		if peer == NetworkManager.local_peer_id():
			_cross_road()
		else:
			_cross_road.rpc_id(peer)

@rpc("authority", "call_remote", "reliable")
func _cross_road() -> void:
	var region := GameSession.get_local_player_world().region_id
	var passage := ExpeditionRoute.forward_passage(region)
	var result := NetworkManager.request_enter_region(passage, ExpeditionRoute.destination(region, passage))
	if not result.success:
		push_error("Roadside passage failed: " + result.message)
