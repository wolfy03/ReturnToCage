extends RefCounted
## The validation-only inbound hold of PlayerItemReplicationService: owner messages wait in arrival
## order while the transport keeps running, and a hold never outlives its session.

func run(t: Node) -> void:
	_test_permission(t)
	var service := PlayerItemReplicationService.new()
	t.add_child(service)
	_test_no_hold_applies_at_once(t, service)
	_test_messages_wait_in_arrival_order(t, service)
	_test_many_held_and_reordered_arrival(t, service)
	_test_session_end_discards(t, service)
	_test_other_session_or_connection_is_discarded(t, service)
	_test_discard_closes_the_hold(t, service)
	service.queue_free()

func _test_permission(t: Node) -> void:
	t.assert_true(PlayerItemReplicationService.inbound_hold_allowed_for(true, PackedStringArray()), "a debug build may hold inbound item messages")
	t.assert_true(PlayerItemReplicationService.inbound_hold_allowed_for(false, PackedStringArray(["--role=B", "--export-validation=lifecycle"])),
		"a release build may hold them in an --export-validation run")
	t.assert_true(not PlayerItemReplicationService.inbound_hold_allowed_for(false, PackedStringArray()), "a normal release session cannot hold them")
	t.assert_true(not PlayerItemReplicationService.inbound_hold_allowed_for(false, PackedStringArray(["--export-validationx", "export-validation=1"])),
		"only the exact validation argument enables the hold")

func _slot_log(service: PlayerItemReplicationService) -> Array:
	var seen: Array = []
	service.slot_result.connect(func(sequence: int, success: bool, _message: String) -> void: seen.append([sequence, success]))
	return seen

func _disconnect_all(service: PlayerItemReplicationService) -> void:
	for connection in service.slot_result.get_connections():
		service.slot_result.disconnect(connection.callable)
	for connection in service.use_item_result.get_connections():
		service.use_item_result.disconnect(connection.callable)

func _test_no_hold_applies_at_once(t: Node, service: PlayerItemReplicationService) -> void:
	var seen := _slot_log(service)
	service._receive_slot_result(1, true, "")
	t.assert_equal(seen, [[1, true]], "without a hold a slot result is applied when it arrives")
	t.assert_true(not service.inbound_hold_open() and service.held_inbound_kinds().is_empty(), "nothing is held by default")
	_disconnect_all(service)

func _test_messages_wait_in_arrival_order(t: Node, service: PlayerItemReplicationService) -> void:
	var seen := _slot_log(service)
	var used: Array = []
	service.use_item_result.connect(func(success: bool, message: String) -> void: used.append([success, message]))
	t.assert_true(service.hold_inbound_for_validation(), "a client-side validation run can open the hold")
	service._pending_item_types[PlayerItemReplicationService.CommandType.USE_ITEM] = true
	service._receive_item_snapshot({})
	service._receive_command_result(PlayerItemReplicationService.CommandType.USE_ITEM, true, "used")
	service._receive_slot_result(7, false, "late")
	t.assert_equal(seen, [], "a held slot result is not applied")
	t.assert_equal(used, [], "a held command result is not applied")
	t.assert_true(service._pending_item_types.has(PlayerItemReplicationService.CommandType.USE_ITEM), "the request stays pending while its reply is held")
	t.assert_equal(Array(service.held_inbound_kinds()), ["item_snapshot", "command_result", "slot_result"], "held messages keep their arrival order")
	var report := service.release_inbound_for_validation()
	t.assert_equal(Array(report.applied), ["item_snapshot", "command_result", "slot_result"], "release applies every held message, oldest first")
	t.assert_equal(report.discarded, 0, "nothing is discarded within one session")
	t.assert_equal(used, [[true, "used"]], "the released command result reaches its listeners once")
	t.assert_equal(seen, [[7, false]], "the released slot result reaches its listeners once")
	t.assert_true(not service._pending_item_types.has(PlayerItemReplicationService.CommandType.USE_ITEM), "the released reply settles the pending request")
	t.assert_true(not service.inbound_hold_open() and service.held_inbound_kinds().is_empty(), "release closes the hold")
	service._receive_slot_result(8, true, "")
	t.assert_equal(seen, [[7, false], [8, true]], "after release, messages apply on arrival again")
	_disconnect_all(service)

func _test_many_held_and_reordered_arrival(t: Node, service: PlayerItemReplicationService) -> void:
	var seen := _slot_log(service)
	service.hold_inbound_for_validation()
	# The result before its snapshot, and out of numeric order: arrival order is what is kept.
	for sequence in [12, 10, 11, 15, 13, 14]:
		service._receive_slot_result(sequence, true, "")
		service._receive_item_snapshot({})
	t.assert_equal(service.held_inbound_kinds().size(), 12, "every message that arrives during the hold is kept")
	service.release_inbound_for_validation()
	t.assert_equal(seen, [[12, true], [10, true], [11, true], [15, true], [13, true], [14, true]],
		"many held messages are applied in the order they arrived, not re-sorted")
	_disconnect_all(service)

func _test_session_end_discards(t: Node, service: PlayerItemReplicationService) -> void:
	var seen := _slot_log(service)
	var before := service.inbound_discarded_count()
	service.hold_inbound_for_validation()
	service._pending_item_types[PlayerItemReplicationService.CommandType.USE_ITEM] = true
	service._receive_command_result(PlayerItemReplicationService.CommandType.USE_ITEM, false, "old session")
	service._receive_slot_result(21, true, "old session")
	service._on_session_ended("manual_leave")
	t.assert_true(not service.inbound_hold_open(), "ending the session closes the hold")
	t.assert_true(service.held_inbound_kinds().is_empty(), "ending the session drops the held messages")
	t.assert_equal(service.inbound_discarded_count(), before + 2, "the dropped messages are counted")
	var report := service.release_inbound_for_validation()
	t.assert_equal(Array(report.applied), [], "a later release has nothing from the ended session to apply")
	t.assert_equal(seen, [], "no held message of an ended session reaches a listener")
	service._receive_slot_result(22, true, "new session")
	t.assert_equal(seen, [[22, true]], "the next session's messages apply normally")
	_disconnect_all(service)

func _test_other_session_or_connection_is_discarded(t: Node, service: PlayerItemReplicationService) -> void:
	var seen := _slot_log(service)
	service.hold_inbound_for_validation()
	service._receive_slot_result(31, true, "")
	service._receive_slot_result(32, true, "")
	service._receive_slot_result(33, true, "")
	service._held_inbound[0].session_id = "another-session"
	service._held_inbound[1].peer_id = service._held_inbound[1].peer_id + 1
	var report := service.release_inbound_for_validation()
	t.assert_equal(report.discarded, 2, "a message held under another session id or another connection is discarded at release")
	t.assert_equal(seen, [[33, true]], "only the message of the current session and connection is applied")
	_disconnect_all(service)

func _test_discard_closes_the_hold(t: Node, service: PlayerItemReplicationService) -> void:
	var seen := _slot_log(service)
	service.hold_inbound_for_validation()
	service._receive_slot_result(41, true, "")
	t.assert_equal(service.discard_inbound_for_validation(), 1, "an explicit discard reports what it dropped")
	t.assert_true(not service.inbound_hold_open(), "an explicit discard closes the hold")
	service._receive_slot_result(42, true, "")
	t.assert_equal(seen, [[42, true]], "after a discard, messages apply on arrival again")
	_disconnect_all(service)
