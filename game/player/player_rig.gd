class_name PlayerRig
extends Node3D
## Picture of a hamster: the skinned model from tools/art3d/build_hamster.py and
## its clips. It only shows what the hero reports; no clip decides anything.

const COATS := ["hero_orange", "hero_banded", "hero_orange", "hero_banded"]
## The third and fourth player wear the same coats with a scarf.
const SCARVES := [Color.TRANSPARENT, Color.TRANSPARENT, Color("2f8f86"), Color("d8a32a")]
const WALK_CLIP_SPEED := 4.2     ## ground speed the clips were posed for
const RUN_CLIP_SPEED := 10.0
const DRAWN_SECONDS := 3.5       ## a weapon goes back out of sight after this

const GROOMING := ["idle_wash", "idle_scratch"]

var _idle_rng := RandomNumberGenerator.new()
var _idle_wait := 0.0
var _next_groom := _idle_rng.randi_range(0, GROOMING.size() - 1)

var talking := false
var webbed := false
var _player: AnimationPlayer
var _skeleton: Skeleton3D
var _acting := 0.0
var _keep := false
var _loco := ""
var _hands: Dictionary[StringName, Node3D] = {}
var _glider: Node3D
var _web: Node3D
var _face: MeshInstance3D
var _blink := -1
var _until_blink := 2.0
var _drawn := 0.0
var _weapon: StringName = &""
var _tool: StringName = &""
static var _coats: Dictionary[int, StandardMaterial3D] = {}

static func coat(slot: int) -> StandardMaterial3D:
	if not _coats.has(slot):
		var material := StandardMaterial3D.new()
		material.albedo_texture = load("res://assets/game/%s.png" % COATS[slot])
		material.normal_enabled = true
		material.normal_texture = load("res://assets/game/hero_normal.png")
		material.normal_scale = 0.8
		material.roughness = 0.88
		material.metallic_specular = 0.2
		material.rim_enabled = true
		material.rim = 0.35
		material.rim_tint = 0.7
		# The drawing's dark brown line around the fur.
		var line := StandardMaterial3D.new()
		line.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		line.albedo_color = Color("4a2814") if slot % 2 == 0 else Color("1d1210")
		line.cull_mode = BaseMaterial3D.CULL_FRONT
		line.grow = true
		line.grow_amount = 0.009
		material.next_pass = line
		_coats[slot] = material
	return _coats[slot]

static func release() -> void:
	_coats.clear()

static func create(slot: int) -> PlayerRig:
	var rig := PlayerRig.new()
	var root := (load("res://assets/game/hero.glb") as PackedScene).instantiate() as Node3D
	rig.add_child(root)
	rig._player = root.find_children("*", "AnimationPlayer", true, false)[0]
	rig._skeleton = root.find_children("*", "Skeleton3D", true, false)[0]
	rig._face = root.find_child("Face", true, false)
	(root.find_child("Coat", true, false) as MeshInstance3D).material_override = coat(slot)
	rig._face.material_override = GameArt.matte(&"face")
	rig._blink = rig._face.find_blend_shape_by_name(&"Blink")
	rig._gear()
	if SCARVES[slot].a > 0.0:
		rig._scarf(SCARVES[slot])
	return rig

func _hold(bone: String) -> BoneAttachment3D:
	var hold := BoneAttachment3D.new()
	_skeleton.add_child(hold)
	hold.bone_name = bone
	return hold

func _gear() -> void:
	var hand := _hold("grip.R")
	for id: String in ["weapon_sword", "weapon_spear", "weapon_sling", "tool_axe", "tool_pick"]:
		var node := GameArt.model(id)
		node.rotation_degrees.x = 20.0 if id == "weapon_sling" else 62.0
		if id.begins_with("tool"):
			node.rotation_degrees.y = 180.0
		node.visible = false
		hand.add_child(node)
		_hands[StringName(id.get_slice("_", 1))] = node
	_glider = GameArt.model("glider")
	_glider.scale = Vector3.ONE * 1.35
	_glider.position = Vector3(0, 1.10, -0.18)
	_glider.visible = false
	add_child(_glider)
	_web = GameArt.model("shot_web")
	_web.scale = Vector3(2.7, 1.2, 2.7)
	_web.position.y = 0.16
	_web.visible = false
	add_child(_web)

func _scarf(color: Color) -> void:
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.165
	torus.outer_radius = 0.255
	torus.rings = 24
	torus.ring_segments = 10
	ring.mesh = torus
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = color
	cloth.roughness = 1.0
	ring.material_override = cloth
	ring.position.y = 0.01
	ring.scale.y = 0.8
	_hold("neck").add_child(ring)

func _clip(id: String) -> String:
	return id if _player.has_animation(id) else id + "-loop"

## Plays one clip over its seconds, above whatever the legs were doing.
func act(id: String, seconds: float, keep: bool = false) -> void:
	_idle_wait = 0.0
	_acting = seconds
	_keep = keep
	_loco = ""
	var clip := _clip(id)
	_player.stop(true)
	_player.play(clip, 0.06, _player.get_animation(clip).length / seconds)

func stop() -> void:
	_acting = 0.0
	_keep = false

func strike(tool: StringName) -> void:
	_tool = tool
	_drawn = 0.0
	act("attack_3" if not tool.is_empty() else "gather", 0.42)

func weapon(id: StringName, attacking: bool) -> void:
	if attacking or (id != _weapon and not _weapon.is_empty()):
		_drawn = DRAWN_SECONDS
		_tool = &""
	_weapon = id

## Grooming is interruptible locomotion, never a locked action. Only time
## spent continuously at rest counts toward the next one-shot.
func _idle_clip(delta: float) -> String:
	if _loco in GROOMING:
		if _player.is_playing():
			return _loco
		_idle_wait = _idle_rng.randf_range(6.0, 11.0)
		return "idle"
	if _idle_wait <= 0.0:
		_idle_wait = _idle_rng.randf_range(3.0, 5.0)
	_idle_wait -= delta
	if _idle_wait > 0.0:
		return "idle"
	var id: String = GROOMING[_next_groom]
	_next_groom = (_next_groom + 1) % GROOMING.size()
	return id

func locomotion(mode: PlayerBody.Mode, velocity: Vector3, delta: float, can_groom: bool) -> void:
	_acting -= delta
	_drawn -= delta
	if _acting <= 0.0 and not _keep:
		_tool = &""
	var shown := _tool if not _tool.is_empty() else (_weapon if _drawn > 0.0 else &"")
	for id in _hands:
		_hands[id].visible = id == shown and mode != PlayerBody.Mode.CLIMB
	_glider.visible = mode == PlayerBody.Mode.GLIDE
	_web.visible = webbed
	if _acting > 0.0 or _keep:
		_blinking(delta)
		return
	var flat := Vector2(velocity.x, velocity.z).length()
	var next := "idle"
	var pace := 1.0
	match mode:
		PlayerBody.Mode.GROUND:
			if flat > 7.6:
				next = "run"
				pace = flat / RUN_CLIP_SPEED
			elif flat > 0.4:
				next = "walk"
				pace = clampf(flat / WALK_CLIP_SPEED, 0.6, 1.7)
			elif talking:
				next = "eat"
		PlayerBody.Mode.AIR: next = "jump" if velocity.y > 0.5 else "fall"
		PlayerBody.Mode.GLIDE: next = "glide"
		PlayerBody.Mode.SWIM:
			next = "swim"
			pace = 0.6 + flat * 0.14
		PlayerBody.Mode.CLIMB:
			next = "climb" if velocity.length() > 1.0 else "climb_idle"
	if next == "idle" and can_groom and shown.is_empty() and not webbed and flat < 0.1:
		next = _idle_clip(delta)
	else:
		_idle_wait = 0.0
	if next != _loco:
		_loco = next
		_player.play(_clip(next), 0.14)
	_player.speed_scale = 1.0
	if absf(_player.get_playing_speed() - pace) > 0.05:
		_player.play(_clip(next), -1, pace)
	_blinking(delta)

func _blinking(delta: float) -> void:
	_until_blink -= delta
	if _until_blink < 0.0:
		_until_blink = randf_range(2.2, 5.0)
	var closed := 1.0 if _keep else clampf(1.0 - absf(_until_blink - 0.08) / 0.08, 0.0, 1.0)
	if _loco in GROOMING:
		var phase := _player.current_animation_position / _player.current_animation_length
		var squint := smoothstep(0.14, 0.24, phase) * (1.0 - smoothstep(0.72, 0.83, phase))
		closed = maxf(closed, squint * (1.0 if _loco == "idle_wash" else 0.88))
	_face.set_blend_shape_value(_blink, closed)
