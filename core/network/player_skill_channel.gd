class_name PlayerSkillChannel
extends Node

# Dedicated RPC node for the player skill messages (protocol v23), created by
# NetworkManager as its child (/root/NetworkManager/PlayerSkills).
#
# Like GameplayNotificationChannel, these RPCs do not live on NetworkManager:
# its RPC table is part of every connection's checksum, and changing it would
# keep an older peer from even receiving the handshake refusal. With the table
# unchanged, a v22 peer is cleanly refused by protocol version.
#
# The request is any_peer (a client asks the host); everything else is
# authority-only, so a client can never send it to the host or another client.
# Every handler lives in NetworkManager and validates the whole payload.

const NODE_NAME := &"PlayerSkills"

@rpc("any_peer", "call_remote", "reliable")
func _request(payload: Variant) -> void:
	NetworkManager._on_player_skill_request(multiplayer.get_remote_sender_id(), payload)

@rpc("authority", "call_remote", "reliable")
func _receive_result(payload: Variant) -> void:
	NetworkManager._receive_player_skill_result(payload)

@rpc("authority", "call_remote", "reliable")
func _receive_state(payload: Variant) -> void:
	NetworkManager._receive_player_skill_state(payload)

@rpc("authority", "call_remote", "reliable")
func _receive_presented(payload: Variant) -> void:
	NetworkManager._receive_player_skill_presented(payload)
