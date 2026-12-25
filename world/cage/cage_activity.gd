class_name CageActivity
extends RefCounted
## One interaction in the personal viewport. The walkable return position never
## moves. All poses, props and timing are local to this instance of the room.
const ACTION := {
	"bed": "UI_CAGE_SLEEP", "wheel": "UI_CAGE_RUN", "house": "UI_CAGE_HIDE_IN",
	"sofa": "UI_CAGE_REST", "table": "UI_CAGE_TEA", "stool": "UI_CAGE_SPIN",
	"shelf": "UI_CAGE_READ", "lamp": "UI_CAGE_LIGHT", "plant": "UI_CAGE_WATER",
	"dish": "UI_CAGE_EAT", "rug": "UI_CAGE_HOP", "fence": "UI_CAGE_LOWER",
	"waterer": "UI_CAGE_DRINK",
}
const TIPS := ["UI_CAGE_TIP_RUG", "UI_CAGE_TIP_WOOD", "UI_CAGE_TIP_METAL", "UI_CAGE_TIP_MOVE"]
const DURATIONS := {"lamp": 0.55, "fence": 0.65, "plant": 2.3, "dish": 3.5, "table": 3.7, "waterer": 3.5}
const BITE_TIME := 0.96
const SIP_TIME := 0.9
const FRONT_VIEW := ["wheel", "bed", "sofa", "house", "stool", "table", "waterer"]
var kind: String
var model: Node3D
var avatar: AnimatedSprite3D
var origin: Vector3
var yaw := 0.0
var center: Vector3
var elapsed := 0.0
var turns := 0.0
var _flipped: bool
var _enabled: bool
var _pixel_size: float
var _billboard: BaseMaterial3D.BillboardMode
var _jump_spot: Vector3
var _props := Node3D.new()
var _effects: Array[Node3D] = []

static func verb(item: Dictionary) -> String:
	if item.get("active",false):
		if item.kind == "lamp":
			return "UI_CAGE_UNLIGHT"
		if item.kind == "fence":
			return "UI_CAGE_RAISE"
	return ACTION[item.kind]

func _init(item: Dictionary, target: Node3D, hamster: AnimatedSprite3D, layout: CageLayout) -> void:
	kind = item.kind
	model = target
	avatar = hamster
	origin = avatar.position
	_pixel_size = avatar.pixel_size
	_billboard = avatar.billboard
	_flipped = avatar.flip_h
	_enabled = item.get("active",false)
	center = model.position.lerp(origin,0.42) + Vector3.UP*0.85
	if kind in FRONT_VIEW:
		yaw = wrapf(model.rotation.y,-PI,PI)
		center = model.position + Vector3.UP*1.05
	elif kind in ["shelf","plant","dish"] and origin.z < model.position.z:
		yaw = PI
	avatar.get_parent().add_child(_props)
	avatar.flip_h = model.position.x < origin.x
	avatar.play(&"idle")
	match kind:
		"bed":
			avatar.flip_h = true
			avatar.play(&"save_sleep")
			for i in 3:
				var letter := Label3D.new()
				letter.text = "Z"
				letter.font_size = 44
				letter.pixel_size = 0.007
				letter.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				letter.outline_size = 9
				letter.outline_modulate = Color("263356")
				_add(letter)
		"wheel":
			avatar.flip_h = false
			# A fully camera-facing sprite leans its head into the rear spokes.
			avatar.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
			avatar.play(&"run")
		"house":
			var eyes := CageModels.new()
			for x in [-0.14,0.14]:
				eyes.ball(x,0,0,0.087,0.13,0.04,"fff6a1")
			_add(eyes.finish())
		"sofa", "stool", "table":
			avatar.flip_h = false
			_crouch()
			if kind == "table":
				_dots(4,"fff1ce",0.074)
		"shelf":
			avatar.flip_h = false
			_crouch()
			var book := CageModels.new()
			for side in [-1,1]:
				book.box(0.18*side,0,0,0.4,0.08,0.48,"ab4131",side*0.32)
				book.box(0.18*side,0.06,0,0.36,0.065,0.45,"fff5d3",side*0.32)
			_add(book.finish())
			var page := CageModels.new()
			page.box(0.18,0,0,0.36,0.018,0.43,"ffe6ad")
			_add(page.finish())
		"plant":
			var can := CageModels.new()
			can.drum(0,0,0,0.46,0.23,"72c7de")
			can.drum(0,0.22,0,0.5,0.035,"abf4f4")
			can.drum(0,0.26,0,0.41,0.009,"347993")
			can.rim(0.24,0,0,0.28,"a6ebeb")
			can.box(-0.29,0.04,0,0.4,0.1,0.1,"72c7de",-0.6)
			_add(can.finish())
			_dots(7,"72e4ff",0.083)
		"dish":
			_crouch()
			_dots(3,"ffda82",0.15)
		"waterer":
			avatar.flip_h = false
			avatar.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
			avatar.pause()
			var drop := CageModels.new()
			drop.ball(0,0,0,0.095,0.145,0.095,"34cfff")
			drop.ball(-0.019,0.013,0.035,0.035,0.052,0.024,"f2ffff")
			_add(drop.finish())
			_dots(3,"d8fffe",0.068)
		"rug":
			var spot := layout.rug_spot(item,Vector2(origin.x,origin.z))
			_jump_spot = Vector3(spot.x,0.15,spot.y)
			center = _jump_spot + Vector3.UP*0.87
			avatar.play(&"jump")
			avatar.pause()
			_dots(10,"ffe48b",0.09)
		"lamp","fence":
			_crouch()
	tick(0.0)

func _crouch() -> void:
	avatar.play(&"save_sleep")
	avatar.pause()
	avatar.frame = 1

func _add(node: Node3D) -> void:
	_effects.append(node)
	_props.add_child(node)

func _dots(count: int, color: String, size: float) -> void:
	for i in count:
		var dot := CageModels.new()
		dot.ball(0,0,0,size,size,size,color)
		_add(dot.finish())

func _hop_to(local: Vector3, progress: float) -> void:
	avatar.position = origin.lerp(model.to_global(local),progress)
	avatar.position.y += sin(PI*progress)*0.49

## Only completed seconds of rest, bites and sips grant recovery.
func recovery_ticks() -> int:
	match kind:
		"bed": return floori(elapsed + 0.00001)
		"dish": return clampi(floori(elapsed + 1.0 - BITE_TIME),0,3)
		"waterer": return clampi(floori(elapsed + 1.0 - SIP_TIME),0,3)
	return 0

func tick(delta: float) -> bool:
	elapsed += delta
	var t := elapsed
	var landing := smoothstep(0.0,0.38,t)
	match kind:
		"bed":
			_hop_to(Vector3(-0.51,0.9+0.018*sin(3*t),0.16),landing)
			if t > 1.53:
				avatar.frame = 4 + int((t-1.53)*4)%4
			for i in 3:
				var p := fposmod(t*0.55 + i/3.0,1.0)
				_effects[i].visible = t > 0.66
				_effects[i].position = model.to_global(Vector3(-0.92-0.32*p,1.55+p,0.14))
				_effects[i].scale = Vector3.ONE*(0.1+sin(p*PI)*0.94)
		"wheel":
			var speed := smoothstep(0.23,1.35,t)
			turns += speed*delta*0.88
			avatar.speed_scale = 0.65 + speed*0.77
			_hop_to(Vector3(0.12,0.41+0.033*absf(sin(t*18)),0.24),landing)
			model.get_node("Moving").rotation.z = -turns*TAU
		"house":
			_hop_to(Vector3(0,0.1,1.06),landing)
			var hide := smoothstep(0.32,0.68,t)
			avatar.pixel_size = _pixel_size*(1.0-0.98*hide)
			avatar.visible = hide < 1
			_effects[0].visible = hide >= 1 and fposmod(t,2.6)>0.14
			_effects[0].position = model.to_global(Vector3(sin(t*2)*0.11,0.52,0.99))
		"sofa":
			var bounce := sin(14*t)*exp(-maxf(t-0.38,0.0)*5.0)
			_hop_to(Vector3(-0.32,0.71+0.1*bounce+0.014*sin(3*t),0.29),landing)
			avatar.frame = 1 if fposmod(t,3.7) < 2.5 else 2
		"stool":
			_hop_to(Vector3(0,0.87,0),landing)
			var spin := maxf(t-0.38,0.0)*4.4
			model.get_node("Moving").rotation.y = spin
			avatar.flip_h = cos(spin) < 0
			avatar.position += model.basis.x*0.085*cos(spin)
		"table":
			_hop_to(Vector3(-0.49,0.8,0.29),landing)
			var lift := smoothstep(0.55,1.28,t)*(1.0-smoothstep(2.6,3.37,t))
			var cup := model.get_node("Moving") as Node3D
			cup.position = Vector3(0.42,0.81,0).lerp(Vector3(0.025,1.28,0.46),lift)
			cup.rotation.z = lift*(0.36+sin(t*7)*0.12)
			for i in 4:
				var p := fposmod(t+i*0.25,1.0)
				_effects[i].position = cup.global_position + Vector3(0.095*sin(t*4+i),0.2+p*0.58,0)
				_effects[i].scale = Vector3.ONE*(0.01+sin(PI*p))
		"shelf":
			_effects[0].position = origin + Vector3(0.42,0.37,0.36).rotated(Vector3.UP,yaw)
			_effects[0].rotation.y = yaw
			_effects[1].rotation.y = yaw
			_effects[1].position = _effects[0].position + Vector3.UP*0.09
			_effects[1].rotation.z = lerpf(0.29,PI-0.29,smoothstep(2.2,2.98,fposmod(t,3.0)))
		"lamp","fence":
			var p := smoothstep(0.0,0.48,t)
			CageModels.apply_switch(model,kind,p if _enabled else 1-p)
		"plant":
			_effects[0].position = model.position + Vector3(0.68,2.1,0)
			_effects[0].rotation.z = 0.94*sin(PI*t/2.3)
			for i in range(1,8):
				var p := fposmod(t*1.6+i/7.0,1.0)
				_effects[i].visible = t > 0.28 and t < 2.06
				_effects[i].position = model.position + Vector3(0.3-p*0.44,1.86-p*p,0.18*cos(i))
			CageModels.apply_switch(model,kind,smoothstep(0.38,1.92,t))
		"dish":
			var bite := fposmod(t,1.0)
			avatar.frame = 2 if bite<0.48 and t<3 else 1
			var mouth := origin+Vector3(-0.45 if avatar.flip_h else 0.45,0.55,0.12).rotated(Vector3.UP,yaw)
			for i in 3:
				var p := clampf(t-i,0,1)
				_effects[i].visible = p>0 and p<BITE_TIME
				_effects[i].position = (model.position+Vector3.UP*0.39).lerp(mouth,p)+Vector3.UP*sin(p*PI)*0.53
		"waterer":
			_drink(t,landing)
		"rug":
			var p := fposmod(t*1.28,1.0)
			avatar.position = origin.lerp(_jump_spot,landing) + Vector3.UP*(4*p*(1-p)*0.85)
			avatar.frame = mini(int(p*6),5)
			avatar.flip_h = int(t*1.28)%2 == 1
			for i in 10:
				var a := TAU*i/10
				_effects[i].position = _jump_spot+Vector3(cos(a)*p,sin(p*PI)*0.32,sin(a)*p)
				_effects[i].scale = Vector3.ONE*maxf(0.01,1-p)
	return t >= DURATIONS.get(kind,INF)

func _drink(t: float, landing: float) -> void:
	# Lean in, blink on the swallow, then settle back onto the step.
	var phase := fposmod(t,1.0)
	var reach := smoothstep(0.37,0.72,phase) * (1.0-smoothstep(SIP_TIME,1.0,phase)) if t<3.0 else 0.0
	var swallow := sin(PI*smoothstep(0.74,1.0,phase)) if t<3.0 else 0.0
	avatar.frame = 4 if swallow>0.55 else (2 if reach>0.5 else 0)
	_hop_to(Vector3(-0.535+0.21*reach,0.338+0.025*swallow,0.16),landing)
	var drop := _effects[0]
	drop.visible = t<3.0 and phase>0.32 and phase<SIP_TIME
	var size := smoothstep(0.32,0.65,phase)*(1.0-smoothstep(0.76,SIP_TIME,phase))
	drop.scale = Vector3.ONE*maxf(0.01,size)
	drop.position = model.to_global(CageModels.SPOUT + Vector3(-0.065*reach,-0.09+0.07*reach,0.06))
	# Air bubbles climb the front of the bottle after each sip.
	for i in 3:
		var p := (t-SIP_TIME-i*0.095)
		var bubble := _effects[i+1]
		bubble.visible = p>=0 and p<2.55
		p = clampf(fposmod(p,1.0)/0.55,0,1)
		bubble.position = model.to_global(Vector3(0.48+0.036*sin(7*p+i),1.29+0.55*p,0.36))
		bubble.scale = Vector3.ONE*maxf(0.01,sin(PI*p))

func finish() -> void:
	_props.free()
	avatar.position = origin
	avatar.flip_h = _flipped
	avatar.visible = true
	avatar.speed_scale = 1.0
	avatar.pixel_size = _pixel_size
	avatar.billboard = _billboard
	avatar.play(&"idle")
	match kind:
		"lamp","plant","fence":
			CageModels.apply_switch(model,kind,1.0 if _enabled else 0.0)
		"wheel","stool":
			model.get_node("Moving").rotation = Vector3.ZERO
		"table":
			model.get_node("Moving").position = Vector3(0.42,0.81,0)
			model.get_node("Moving").rotation = Vector3.ZERO
