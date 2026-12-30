class_name EnemyRig
extends Node3D
## Moves the jointed enemy models from tools/art3d/build_foes.py. It reads the
## foe and changes nothing in it.

const SIZE := {&"sewer_rat": 1.1, &"sewer_beetle": 1.15, &"frog": 1.15, &"cave_spider": 1.15, &"caterpillar": 1.15, &"pigeon_diver": 1.25}
var _kind: StringName
var _root: Node3D
var _parts: Dictionary[String, Node3D] = {}
var _rest: Dictionary[String, Vector3] = {}
var _rat: AnimalRig
var _alarm: Label3D
var _clock := randf() * 10.0
var _walk := 0.0
var _serial := -1
var _flash := 0.0
var _hurt: StandardMaterial3D
var _meshes: Array[Node] = []

static func create(kind: StringName) -> EnemyRig:
	var rig := EnemyRig.new()
	rig._kind = kind
	if kind == &"sewer_rat":
		rig._rat = AnimalRig.create("foe_sewer_rat")
		rig._root = rig._rat
	else:
		rig._root = GameArt.model("foe_" + kind, &"fur" if kind in [&"pigeon_diver", &"caterpillar"] else &"face")
	rig.add_child(rig._root)
	rig.scale = Vector3.ONE * SIZE[kind]
	for node: Node in rig._root.find_children("*", "Node3D", true, false):
		rig._parts[String(node.name)] = node
		rig._rest[String(node.name)] = node.position
	rig._meshes = rig._root.find_children("*", "MeshInstance3D", true, false)
	rig._hurt = StandardMaterial3D.new()
	rig._hurt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rig._hurt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rig._hurt.albedo_color = Color(1, 1, 1, 0)
	for mesh: MeshInstance3D in rig._meshes:
		mesh.material_overlay = rig._hurt
	rig._alarm = Label3D.new()
	rig._alarm.text = "!"
	rig._alarm.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	rig._alarm.no_depth_test = true
	rig._alarm.font_size = 150
	rig._alarm.outline_size = 34
	rig._alarm.pixel_size = 0.006
	rig._alarm.modulate = Color("ff5a3c")
	rig._alarm.outline_modulate = Color("fff2d8")
	rig._alarm.position.y = 1.55
	rig._alarm.visible = false
	rig.add_child(rig._alarm)
	return rig

func _turn(part: String, degrees: Vector3, weight: float = 0.35) -> void:
	var node := _parts[part]
	node.rotation = node.rotation.lerp(degrees * (PI / 180.0), weight)

func flash() -> void:
	_flash = 1.0

func show_foe(foe: EnemyBody, delta: float) -> void:
	_clock += delta
	_flash = move_toward(_flash, 0.0, delta * 5.0)
	var speed := Vector2(foe.velocity.x, foe.velocity.z).length()
	_walk += delta * clampf(speed, 0.0, 9.0) * 2.4
	var state := foe.state
	if _serial != foe.serial:
		_serial = foe.serial
		if state == EnemyBody.State.HURT or state == EnemyBody.State.GONE:
			_flash = 1.0
	var warn := clampf(foe.since / float(foe.rule.windup), 0.0, 1.0) if state == EnemyBody.State.WINDUP else 0.0
	var tint := Color(1, 1, 1, _flash * 0.8)
	if warn > 0.0:
		tint = Color(1.0, 0.25, 0.1, 0.35 * absf(sin(foe.since * 16.0)))
	_hurt.albedo_color = tint
	_alarm.visible = warn > 0.0
	_alarm.scale = Vector3.ONE * (1.0 + 0.4 * maxf(0.0, 1.0 - warn * 4.0))
	basis = Basis(basis.get_rotation_quaternion().slerp(Basis.looking_at(foe.heading).get_rotation_quaternion(), 1.0 - exp(-14.0 * delta))).scaled(Vector3.ONE * SIZE[_kind])
	var squash := Vector3.ONE
	if warn > 0.0:
		squash = Vector3(1.0 + 0.10 * warn, 1.0 - 0.18 * warn, 1.0 + 0.10 * warn)
	elif state == EnemyBody.State.STRIKE and foe.since < 0.15:
		squash = Vector3(0.92, 1.06, 1.14)
	elif state == EnemyBody.State.GONE:
		var left := clampf(1.0 - (foe.since - 0.45) / 0.6, 0.0, 1.0)
		squash = Vector3.ONE * maxf(left, 0.01)
		_root.rotation.z = lerpf(_root.rotation.z, PI * 0.95, 1.0 - exp(-9.0 * delta))
		_root.position.y = lerpf(_root.position.y, 0.7 * left, 1.0 - exp(-9.0 * delta))
	if state != EnemyBody.State.GONE:
		_root.rotation.z = 0.0
		_root.position.y = 0.0
	_root.scale = _root.scale.lerp(squash, 1.0 - exp(-20.0 * delta))
	var strike := 1.0 if state == EnemyBody.State.STRIKE else 0.0
	var s := sin(_walk)
	match _kind:
		&"sewer_rat":
			_rat.speed = clampf(speed / 7.0, 0.0, 1.2)
			if state == EnemyBody.State.STRIKE and foe.since < delta * 1.5:
				_rat.strike()
		&"sewer_beetle":
			for i in 6:
				var side := -1.0 if i % 2 == 0 else 1.0
				var phase := s if (i + i / 2) % 2 == 0 else -s
				_turn("Leg%d" % i, Vector3(0, phase * 24.0, side * -absf(phase) * 6.0))
			_turn("Head", Vector3(-22.0 * warn + 16.0 * strike, sin(_clock * 1.3) * 7.0, 0))
			_turn("Body", Vector3(9.0 * warn - 7.0 * strike, 0, s * 2.0))
		&"cave_spider":
			for i in 8:
				var phase := sin(_walk * 1.2 + (0.0 if (i + i / 2) % 2 == 0 else PI))
				var side := -1.0 if i % 2 == 0 else 1.0
				_turn("Leg%d" % i, Vector3((-34.0 * warn if i < 2 else 0.0), phase * 17.0, side * maxf(0.0, phase) * 9.0))
			_turn("Body", Vector3(14.0 * warn - 12.0 * strike, 0, 0))
			_parts["Body"].position = _rest["Body"] + Vector3.UP * (sin(_clock * 2.2) * 0.02)
		&"frog":
			var air := clampf(absf(foe.velocity.y) / 4.0, 0.0, 1.0)
			for side: String in ["L", "R"]:
				_turn("Leg" + side, Vector3(-62.0 * air, 0, 0), 0.4)
				_turn("Arm" + side, Vector3(38.0 * air, 0, 0), 0.4)
			_turn("Body", Vector3(clampf(foe.velocity.y * 4.0, -24.0, 24.0), 0, 0))
			_turn("Head", Vector3(-10.0 * warn + sin(_clock * 3.0) * 1.5, 0, 0))
		&"caterpillar":
			for i in 6:
				var hump := maxf(0.0, sin(_walk * 1.6 - i * 0.9))
				if warn > 0.0:
					hump = warn * sin((i + 0.5) / 6.0 * PI) * 2.4
				var node := _parts["Seg%d" % i]
				node.position = node.position.lerp(_rest["Seg%d" % i] + Vector3(sin(_clock * 1.7 + i) * 0.02, hump * 0.13, -0.20 * strike * (i / 5.0) + 0.12 * warn * (i / 5.0)), 0.3)
			var head := _parts["Head"]
			head.position = head.position.lerp(_rest["Head"] + Vector3(0, 0.12 * warn + 0.03 * maxf(0.0, sin(_walk * 1.6 - 5.4)), -0.42 * strike + 0.14 * warn), 0.4)
			_turn("Head", Vector3(14.0 * warn - 14.0 * strike, sin(_clock) * 9.0 * (1.0 - warn), 0))
		&"pigeon_diver":
			var flap := sin(_clock * (15.0 if warn > 0.0 else 9.0)) * 34.0
			var tuck := strike * clampf(1.0 - foe.since / 0.7, 0.0, 1.0)
			_turn("WingL", Vector3(0, -52.0 * tuck, -flap * (1.0 - tuck) - 8.0), 0.5)
			_turn("WingR", Vector3(0, 52.0 * tuck, flap * (1.0 - tuck) + 8.0), 0.5)
			_turn("LegL", Vector3(-55.0 + 70.0 * tuck, 0, 0))
			_turn("LegR", Vector3(-55.0 + 70.0 * tuck, 0, 0))
			_turn("Body", Vector3(26.0 * warn - 34.0 * tuck, 0, 0), 0.2)
			_turn("Head", Vector3(-20.0 * warn + 24.0 * tuck, 0, 0), 0.2)
