class_name AnimalRig
extends Node3D
## Procedural animation of the jointed animal models. It only reads what the
## owner tells it; movement never waits for a pose.

enum Pose { GROUND, AIR, GLIDE, CLIMB, SWIM }
var pose := Pose.GROUND
var speed := 0.0          ## share of full running speed, 0..1.4
var vertical := 0.0
var talking := false
var _parts: Dictionary[String, Node3D] = {}
var _rest: Dictionary[String, Vector3] = {}
var _phase := 0.0
var _clock := randf() * 10.0
var _strike := 0.0
var _squash := 0.0
var _tools: Dictionary[StringName, Node3D] = {}
var _glider: Node3D
var _root: Node3D

static func create(model: String) -> AnimalRig:
	var rig := AnimalRig.new()
	rig._root = GameArt.model(model, &"fur")
	rig.add_child(rig._root)
	for part: String in ["Body", "Head", "ArmL", "ArmR", "LegL", "LegR", "Tail", "EarL", "EarR"]:
		var node := rig._root.find_child(part, true, false) as Node3D
		rig._parts[part] = node
		rig._rest[part] = node.position
	return rig

func add_gear() -> void:
	for tool: StringName in [&"axe", &"pick"]:
		var node := GameArt.model("tool_" + tool)
		_parts["ArmR"].add_child(node)
		node.position = Vector3(-0.02, -0.17, -0.15)
		node.rotation_degrees = Vector3(-60, 0, 0)
		node.visible = false
		_tools[tool] = node
	_glider = GameArt.model("glider")
	_glider.scale = Vector3.ONE * 1.35
	_glider.position = Vector3(0, 1.22, -0.05)
	_glider.visible = false
	add_child(_glider)

func strike(tool: StringName = &"") -> void:
	_strike = 1.0
	for id in _tools:
		_tools[id].visible = id == tool

func land(impact: float) -> void:
	_squash = clampf(impact / 16.0, 0.15, 1.0)

func _turn(part: String, degrees: Vector3, weight: float) -> void:
	var node := _parts[part]
	node.rotation = node.rotation.lerp(degrees * (PI / 180.0), weight)

func _process(delta: float) -> void:
	_clock += delta
	_phase = fmod(_phase + delta * (5.0 + 11.0 * speed) * (1.0 if speed > 0.03 else 0.0), TAU)
	_strike = move_toward(_strike, 0.0, delta * 3.2)
	_squash = move_toward(_squash, 0.0, delta * 4.5)
	var w := 1.0 - exp(-16.0 * delta)
	var s := sin(_phase)
	var breath := sin(_clock * 2.6)
	var stride := minf(speed, 1.0)
	var lift := 0.0
	var ears := 0.0
	match pose:
		Pose.GROUND:
			var lean := -24.0 * stride
			_turn("Body", Vector3(lean, 0, s * 4.0 * stride), w)
			_turn("Head", Vector3(-lean * 0.8 + (breath * 1.5 if speed < 0.05 else 0.0), sin(_clock * 0.7) * 9.0 * (1.0 - stride), 0), w)
			_turn("LegL", Vector3(s * 52.0 * stride, 0, 0), w)
			_turn("LegR", Vector3(-s * 52.0 * stride, 0, 0), w)
			_turn("ArmL", Vector3(-s * 46.0 * stride + breath * 2.0, 0, 0), w)
			_turn("ArmR", Vector3(s * 46.0 * stride - breath * 2.0, 0, 0), w)
			lift = absf(cos(_phase)) * 0.09 * stride
			ears = -14.0 * stride
		Pose.AIR:
			var rise := clampf(vertical / 8.0, -1.0, 1.0)
			_turn("Body", Vector3(-14.0 * rise, 0, 0), w)
			_turn("Head", Vector3(12.0 * rise, 0, 0), w)
			_turn("LegL", Vector3(-32 + 40 * rise, 0, 0), w)
			_turn("LegR", Vector3(-12 + 30 * rise, 0, 0), w)
			_turn("ArmL", Vector3(75, 0, 20), w)
			_turn("ArmR", Vector3(75, 0, -20), w)
			ears = 22.0 * -rise
		Pose.GLIDE:
			_turn("Body", Vector3(-16 + breath * 3, 0, 0), w)
			_turn("Head", Vector3(14, 0, 0), w)
			_turn("LegL", Vector3(-30 + sin(_clock * 4) * 9, 0, 0), w)
			_turn("LegR", Vector3(-30 - sin(_clock * 4) * 9, 0, 0), w)
			_turn("ArmL", Vector3(128, 0, 8), w)
			_turn("ArmR", Vector3(128, 0, -8), w)
			ears = -20.0
		Pose.CLIMB:
			_turn("Body", Vector3(-4, 0, s * 9.0 * stride), w)
			_turn("Head", Vector3(16, 0, 0), w)
			_turn("LegL", Vector3(30 + s * 32 * stride, 0, 0), w)
			_turn("LegR", Vector3(30 - s * 32 * stride, 0, 0), w)
			_turn("ArmL", Vector3(95 - s * 34 * stride, 0, 0), w)
			_turn("ArmR", Vector3(95 + s * 34 * stride, 0, 0), w)
		Pose.SWIM:
			_turn("Body", Vector3(-62, 0, s * 6), w)
			_turn("Head", Vector3(56, 0, 0), w)
			_turn("LegL", Vector3(s * 30, 0, 0), w)
			_turn("LegR", Vector3(-s * 30, 0, 0), w)
			_turn("ArmL", Vector3(60 + s * 45, 0, 0), w)
			_turn("ArmR", Vector3(60 - s * 45, 0, 0), w)
			lift = sin(_clock * 2.0) * 0.05
	if talking:
		_turn("Head", Vector3(sin(_clock * 9.0) * 7.0, 0, sin(_clock * 3.1) * 5.0), w)
		_turn("ArmL", Vector3(40 + sin(_clock * 6.0) * 24.0, 0, 0), w)
	if _strike > 0.0:
		var swing := sin((1.0 - _strike) * PI)
		_parts["ArmR"].rotation.x = deg_to_rad(125.0 * swing - 10.0)
		_parts["Body"].rotation.x += deg_to_rad(-13.0 * swing) * 0.3
	elif not _tools.is_empty():
		for id in _tools:
			_tools[id].visible = false
	_turn("Tail", Vector3(breath * 5.0 - 18.0 * stride, sin(_clock * 2.1) * 8.0, 0), w)
	_turn("EarL", Vector3(ears, 0, 0), w)
	_turn("EarR", Vector3(ears, 0, 0), w)
	if _glider != null:
		_glider.visible = pose == Pose.GLIDE
		_glider.rotation.z = sin(_clock * 3.0) * 0.05
	_parts["Body"].position = _rest["Body"] + Vector3(0, lift + breath * 0.004, 0)
	_root.scale = Vector3(1.0 + 0.16 * _squash, 1.0 - 0.24 * _squash, 1.0 + 0.16 * _squash)
