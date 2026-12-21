class_name PerkChannel
extends Node

# Dedicated RPC node for constellation perk messages (protocol v24), created by
# NetworkManager as its child (/root/NetworkManager/Perks). Like
# PlayerSkillChannel it keeps NetworkManager's RPC table, and with it the clean
# refusal of older peers, unchanged. The request is any_peer; the replies are
# authority-only. Every handler lives in NetworkManager and validates the whole
# payload.

const NODE_NAME := &"Perks"

@rpc("any_peer", "call_remote", "reliable")
func _request(payload: Variant) -> void:
	NetworkManager._on_perk_request(multiplayer.get_remote_sender_id(), payload)

@rpc("authority", "call_remote", "reliable")
func _receive_result(payload: Variant) -> void:
	NetworkManager._receive_perk_result(payload)

@rpc("authority", "call_remote", "reliable")
func _receive_state(payload: Variant) -> void:
	NetworkManager._receive_perk_state(payload)
