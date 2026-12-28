extends SceneTree
## High-resolution foliage for the meadow shader. Rebuild with Godot --headless
## --script res://tools/art/paint_meadow.gd. No external source images.
const ROOT := "res://assets/decorations/forest/meadow/"
const SCALE := 4
const SIZE := Vector2i(112, 144)
const LEAF := ["152e20","234829","3a672b","598628","84ac2d","aaca3f","d3e85d"]
const FLOWER := ["995017","d3760e","f9a311","ffcb18","ffe647","fff68c","fffed2"]
const SEED := ["74603a","af8144","d09f52","e9bd6f","f5d885","fff0ae","ffffd3"]
var rng := RandomNumberGenerator.new()
var art: Image

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(ROOT))
	for kind in ["dandelion", "seed_clock", "foxtail", "meadow_grass", "fern"]:
		rng.seed = kind.hash()
		var size := Vector2i(62,56) if kind == "fern" else SIZE
		art = Image.create(size.x*SCALE, size.y*SCALE, false, Image.FORMAT_RGBA8)
		if kind == "fern":
			_fern()
		else:
			_grass(kind)
		# Maximum horizontal UV bend is under 5 map pixels, including contact.
		var bounds := art.get_used_rect()
		var margin := 3 if kind == "fern" else 6
		var inset := Vector2i(margin,1)*SCALE
		if not Rect2i(inset, size*SCALE - 2*inset).encloses(bounds):
			push_error("Insufficient wind clearance: %s %s" % [kind,bounds])
			quit(1)
			return
		print(kind, " ", bounds)
		if art.save_png(ROOT + kind + ".png") != OK:
			quit(1)
			return
	quit()

func _grass(kind: String) -> void:
	for i in 18:
		_blade(rng.randf_range(-43,43), rng.randf_range(38,94), rng.randf_range(1.1,3.1), false)
	match kind:
		"dandelion":
			_stem(Vector2(45,32))
			_bloom(Vector2(45,32), 1.0)
			_stem(Vector2(84,68))
			_bloom(Vector2(84,68), 0.62)
		"seed_clock":
			_stem(Vector2(69,34))
			_clock(Vector2(69,34))
		"foxtail":
			for tip: Vector2 in [Vector2(29,53),Vector2(61,40),Vector2(84,58)]:
				_stem(tip)
				_spike(tip)
	for i in 13:
		var side := 1 if i % 2 else -1
		_blade(side * rng.randf_range(12,44), rng.randf_range(29,77) * (1.0-i*0.035), rng.randf_range(3,7), true)
	for i in 9:
		_blade(rng.randf_range(-44,44), rng.randf_range(14,45), rng.randf_range(1,2.2), false)

func _dab(point: Vector2, radius: float, color: Color) -> void:
	var center := Vector2i((point*SCALE).round())
	radius *= SCALE
	var m := floori(radius)
	for y in range(-m, m+1):
		for x in range(-m, m+1):
			if x*x+y*y <= radius*radius:
				art.set_pixelv(center + Vector2i(x,y), color)

func _line(a: Vector2, b: Vector2, color: Color, radius := 0.38) -> void:
	var steps := maxi(1, ceili(a.distance_to(b)*SCALE*1.3))
	for i in steps+1:
		_dab(a.lerp(b, float(i)/steps), radius, color)

func _blade(dx: float, height: float, width: float, tooth: bool) -> void:
	var root := Vector2(56 + rng.randf_range(-3,3), 139 + rng.randf_range(-1,1))
	var bend := rng.randf_range(0.18,0.56)
	var tint := rng.randi_range(-1,0)
	for i in 481:
		var t := float(i)/480
		var p := root + Vector2(dx * pow(t,1.45), -height*t*(1.0-bend*t*t))
		var tangent := Vector2(dx*1.45*pow(t,0.45), -height*(1.0-3.0*bend*t*t))
		var normal := Vector2(-tangent.y,tangent.x).normalized()
		var r := width * sin(PI*pow(t,1.26))
		if tooth:
			var phase := fposmod(t*6,1.0)
			r *= 0.56 + 0.56 * minf(phase*1.23, (1.0-phase)*5)
		var value := clampi(int(2+3.2*t)+tint,1,5)
		var edge := minf(0.46, r*0.34)
		var span := ceili((r + edge)*SCALE)
		for j in range(-span,span+1):
			var d := float(j)/SCALE
			var shade := value + (1 if d < 0 else -1)
			if absf(d) > r:
				shade = maxi(0,value-3)
			elif absf(d) < 0.24 or absf(d+r*0.72) < 0.17:
				shade = mini(6,value+2)
			_dab(p+normal*d,0.25,Color(LEAF[shade]))

func _stem(tip: Vector2) -> void:
	for i in 620:
		var t := i/619.0
		var p := Vector2(56,139).lerp(tip,t)
		p.x += sin(t*PI) * (6 if tip.x < 56 else -6)
		for j in range(-9,10):
			var shade: int = [0,2,3,4,5,6,6,5,5,4,4,4,3,3,3,2,2,1,0][j+9]
			_dab(p+Vector2(j*0.25,0),0.25,Color(LEAF[shade]))

func _fern() -> void:
	for tip: Vector2 in [Vector2(13,14),Vector2(48,13),Vector2(7,30),Vector2(55,31),Vector2(32,8)]:
		var root := Vector2(31,52)
		var bend := Vector2(0,-9) if tip.x != 32 else Vector2(-4,0)
		for i in range(1,12):
			var t := float(i)/12
			var p := root.lerp(tip,t) + bend*sin(t*PI)
			var axis := (tip-root + PI*bend*cos(t*PI)).normalized()
			for side in [-1,1]:
				var dir := axis.rotated(float(side)*1.04)
				var reach := 7.0 * sin(PI*pow(t,0.74)) + 1.0
				for layer in 3:
					for j in 44:
						var f := j/43.0
						var center := p + dir*reach*f + axis*f*f*2.2
						var radius := (1.7-0.75*t)*sin(PI*f)
						match layer:
							0: _dab(center,radius+0.31,Color(LEAF[1]))
							1: _dab(center,radius,Color(LEAF[3+int(t*2)]))
							2: _dab(center+Vector2(0,-radius*0.48),radius*0.30,Color(LEAF[5]))
		for layer in 2:
			for i in 200:
				var t := i/199.0
				var p := root.lerp(tip,t) + bend*sin(t*PI)
				match layer:
					0: _dab(p,1.24-0.7*t,Color(LEAF[1]))
					1: _dab(p,0.72-0.5*t,Color(LEAF[5]))
	for layer in 2:
		for i in 260:
			var a := i/259.0*TAU*1.45
			var point := Vector2(37,9) + Vector2.LEFT.rotated(a)*(5.0-a*0.48)
			match layer:
				0: _dab(point,1.45,Color(LEAF[1]))
				1: _dab(point,0.88,Color(LEAF[5]))

func _bloom(p: Vector2, size: float) -> void:
	_dab(p+Vector2(0,4),11*size,Color(LEAF[1]))
	for layer in 6:
		var count := 54-layer*8
		for i in count:
			var a := TAU*i/count + layer
			var ray := Vector2(cos(a),sin(a)*0.63)
			var length := (24-layer*3.7+rng.randf_range(-1.8,1.8))*size
			var end := p+ray*length-Vector2(0,layer*size)
			var shade := clampi(layer/2+int(2-sin(a))+rng.randi_range(0,1),1,5)
			_line(p,end,Color(FLOWER[shade-1]),0.92*size)
			_dab(end,1.35*size,Color(FLOWER[shade]))
			_line(end-ray*3*size,end,Color(FLOWER[shade+1]))
	_dab(p-Vector2(0,5)*size,3*size,Color("ffdb32"))

func _clock(p: Vector2) -> void:
	_dab(p,3.4,Color(SEED[4]))
	for i in 174:
		var ray := Vector2.RIGHT.rotated(i*2.4)
		var end := p + ray * (sqrt((i+3)/177.0)*25+rng.randf_range(-1,1))
		var shade := Color("fffffd") if ray.y < 0 else Color("e9f1ed")
		_line(p.lerp(end,0.13),end,Color("e2e8dc",0.90),0.29)
		for j in 5:
			_line(end,end+Vector2.RIGHT.rotated(j*TAU/5)*rng.randf_range(1.6,3.6),shade,0.40)
		_dab(end,0.8,Color("ffffff"))

func _spike(tip: Vector2) -> void:
	var axis := Vector2((tip.x-56)*0.26, -19)
	_line(tip-axis,tip+axis,Color(SEED[2]),2.4)
	for i in 48:
		var t := i/47.0
		var p := tip + axis*(t-0.5)*2
		var side := -1 if i%2 else 1
		var end := p + Vector2(side*5,-7)*(0.48+sin(t*PI)*0.52)
		_line(p,p.lerp(end,1.7),Color(SEED[4]),0.24)
		_line(p,end,Color(SEED[1]),1.26)
		_line(p+Vector2(-0.5,0),end,Color(SEED[4 if side < 0 else 2]),0.76)
		_dab(end,1.42,Color(SEED[2]))
		_dab(end-Vector2(0.45,0.45),0.93,Color(SEED[5 if side < 0 else 3]))
