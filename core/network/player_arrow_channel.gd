class_name PlayerArrowChannel
extends Node
## A separate RPC table keeps the handshake method IDs stable for v33 peers.
const NODE_NAME := &"PlayerArrows"

@rpc("authority", "call_remote", "reliable")
func receive(world_id: StringName, revision: int, peer_id: int, weapon_id: StringName, origin: Vector3, facing: float, heading: Vector3) -> void:
	NetworkManager._receive_player_arrow(world_id, revision, peer_id, weapon_id, origin, facing, heading)
