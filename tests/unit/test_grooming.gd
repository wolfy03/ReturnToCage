extends RefCounted

const GROUND := PlayerBody.Mode.GROUND

func run(t: Node) -> void:
	var rig := PlayerRig.create(0)
	t.add_child(rig)
	var player := rig._player
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	rig._next_groom = 0
	rig.locomotion(GROUND, Vector3.ZERO, 2.9, true)
	t.assert_equal(rig._loco, "idle", "rest starts with ordinary breathing")
	rig.locomotion(GROUND, Vector3.ZERO, 2.2, true)
	t.assert_equal(player.current_animation, "idle_wash", "both paws wash the face")
	for i in 25:
		player.advance(1.0 / 30)
	rig.locomotion(GROUND, Vector3.ZERO, 0.01, true)
	t.assert_true(rig._face.get_blend_shape_value(rig._blink) > 0.9, "eyes close during the wipe")
	var paw := rig._skeleton.find_bone("grip.L")
	t.assert_true(rig._skeleton.get_bone_global_pose(paw).origin.y > 0.65, "paws reach the cheeks")
	player.advance(2.0)
	rig.locomotion(GROUND, Vector3.ZERO, 0.01, true)
	t.assert_equal(rig._loco, "idle", "a wash finishes without looping")
	rig.locomotion(GROUND, Vector3.ZERO, 5.9, true)
	t.assert_equal(rig._loco, "idle", "grooming leaves a quiet interval")
	rig.locomotion(GROUND, Vector3.ZERO, 5.2, true)
	t.assert_equal(player.current_animation, "idle_scratch", "the other idle plays next")
	for i in 15:
		player.advance(1.0 / 30)
	var planted := {}
	for bone in ["grip.L", "grip.R", "foot.R", "foot.L"]:
		var index := rig._skeleton.find_bone(bone)
		var pos := rig._skeleton.get_bone_global_pose(index).origin
		t.assert_true(pos.y > 0.03 and pos.y < 0.09, bone + " settles before scratching")
		if bone != "foot.L":
			planted[index] = pos
	for i in 13:
		player.advance(1.0 / 30)
	var foot := rig._skeleton.find_bone("foot.L")
	var ear := rig._skeleton.find_bone("ear.L")
	# Toe tip relative to the ankle in the imported skeleton.
	var toes := rig._skeleton.get_bone_global_pose(foot) * Vector3(0, -0.036, 0.159)
	t.assert_true(toes.distance_to(rig._skeleton.get_bone_global_pose(ear).origin) < 0.08, "hind toes reach behind the ear")
	for index in planted:
		t.assert_true(rig._skeleton.get_bone_global_pose(index).origin.distance_to(planted[index]) < 0.01, "supporting paw stays planted")
	rig.locomotion(GROUND, Vector3.RIGHT * 4.0, 0.01, true)
	t.assert_equal(rig._loco, "walk", "movement interrupts a scratch immediately")
	for i in 9:
		player.advance(1.0 / 30)
	var leg := rig._skeleton.find_bone("thigh.L")
	t.assert_true(rig._skeleton.get_bone_pose_position(leg).is_equal_approx(rig._skeleton.get_bone_rest(leg).origin), "walking restores the hip after a scratch")
	rig.locomotion(GROUND, Vector3.ZERO, 12.0, false)
	t.assert_equal(rig._loco, "idle", "building and menus suppress grooming")
	rig.locomotion(GROUND, Vector3.ZERO, 5.1, true)
	rig.act("attack_1", 0.42)
	t.assert_equal(player.current_animation, "attack_1", "an attack interrupts washing immediately")
	rig.weapon(&"sword", true)
	rig.locomotion(GROUND, Vector3.ZERO, 1.0, true)
	t.assert_equal(rig._loco, "idle", "a drawn weapon keeps the paws free")
	rig.locomotion(GROUND, Vector3.ZERO, 6.0, true)
	for i in 28:
		player.advance(1.0 / 30)
	rig.act("attack_1", 0.42)
	for i in 6:
		player.advance(1.0 / 30)
	t.assert_true(rig._skeleton.get_bone_pose_position(leg).is_equal_approx(rig._skeleton.get_bone_rest(leg).origin), "attacking restores the hip after a scratch")
	rig.free()
	GameArt.release()
