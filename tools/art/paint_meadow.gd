extends SceneTree
## Original pixel art for the forest verge. Rebuild with Godot --headless
## --script res://tools/art/paint_meadow.gd. No external source images.
const ROOT := "res://assets/decorations/forest/"
const SIZE := Vector2i(112, 144)
const LEAF := ["152e20","234829","3a672b","598628","84ac2d","aaca3f","d3e85d"]
const FLOWER := ["995017","d3760e","f9a311","ffcb18","ffe647","fff68c","fffed2"]
const SEED := ["74603a","af8144","d09f52","e9bd6f","f5d885","fff0ae","ffffd3"]
var rng := RandomNumberGenerator.new()
var art: Image

func _initialize() -> void:
	for kind in ["dandelion", "seed_clock", "foxtail", "meadow_grass"]:
		rng.seed = kind.hash()
		art = Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
		for i in 18:
			_blade(rng.randf_range(-48,48), rng.randf_range(38,94), rng.randf_range(1.1,3.1), false)
		match kind:
			"dandelion":
				_stem(Vector2(45,32))
				_bloom(Vector2(45,32), 1.0)
				_stem(Vector2(87,68))
				_bloom(Vector2(87,68), 0.62)
			"seed_clock":
				_stem(Vector2(69,34))
				_clock(Vector2(69,34))
			"foxtail":
				for tip in [Vector2(29,53),Vector2(61,40),Vector2(87,58)]:
					_stem(tip)
					_spike(tip)
		for i in 13:
			var side := 1 if i % 2 else -1
			_blade(side * rng.randf_range(12,50), rng.randf_range(29,77) * (1.0-i*0.035), rng.randf_range(3,7), true)
		for i in 9:
			_blade(rng.randf_range(-44,44), rng.randf_range(14,45), rng.randf_range(1,2.2), false)
		var bounds := art.get_used_rect()
		assert(Rect2i(1,1,110,142).encloses(bounds))
		print(kind, " ", bounds)
		if art.save_png(ROOT + kind + ".png") != OK:
			quit(1)
			return
	quit()

func _dab(point: Vector2, radius: float, color: Color) -> void:
	var center := Vector2i(point.round())
	var m := floori(radius)
	for y in range(-m, m+1):
		for x in range(-m, m+1):
			if x*x+y*y <= radius*radius:
				art.set_pixelv(center + Vector2i(x,y), color)

func _line(a: Vector2, b: Vector2, color: Color) -> void:
	var steps := maxi(1, ceili(a.distance_to(b)*1.3))
	for i in steps+1:
		_dab(a.lerp(b, float(i)/steps), 0, color)

func _blade(dx: float, height: float, width: float, tooth: bool) -> void:
	var root := Vector2(56 + rng.randf_range(-3,3), 139 + rng.randf_range(-1,1))
	var bend := rng.randf_range(0.18,0.56)
	var tint := rng.randi_range(-1,0)
	for i in 161:
		var t := float(i)/160
		var p := root + Vector2(dx * pow(t,1.45), -height*t*(1.0-bend*t*t))
		var tangent := Vector2(dx*1.45*pow(t,0.45), -height*(1.0-3.0*bend*t*t))
		var normal := Vector2(-tangent.y,tangent.x).normalized()
		var r := width * sin(PI*pow(t,1.26))
		if tooth:
			r *= 0.55+fposmod(t*6,1.0)*0.6
		var value := clampi(int(2+3*t)+tint,1,5)
		for j in range(-ceili(r)-1,ceili(r)+2):
			var shade := value + (1 if j < 0 else -1)
			if absf(j) > r: shade = 0
			elif j == 0: shade = value+1
			_dab(p+normal*j,0,Color(LEAF[shade]))

func _stem(tip: Vector2) -> void:
	for i in 260:
		var t := i/259.0
		var p := Vector2(56,139).lerp(tip,t)
		p.x += sin(t*PI) * (6 if tip.x < 56 else -6)
		for j in 6:
			_dab(p+Vector2(j-3,0),0,Color(LEAF[[0,5,6,4,2,0][j]]))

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
			_line(p,end,Color(FLOWER[shade-1]))
			_dab(end,1.35*size,Color(FLOWER[shade]))
			_line(end-ray*3*size,end,Color(FLOWER[shade+1]))
	_dab(p-Vector2(0,5)*size,3*size,Color("ffdb32"))

func _clock(p: Vector2) -> void:
	_dab(p,6,Color(SEED[2]))
	for i in 138:
		var ray := Vector2.RIGHT.rotated(i*2.4)
		var end := p + ray * (sqrt((i+3)/141.0)*25+rng.randf_range(-1,1))
		var shade := Color("f6f8db") if ray.y < 0 else Color("d2d9be")
		_line(p.lerp(end,0.27),end,Color("bccbae",0.68))
		for j in 5:
			_line(end,end+Vector2.RIGHT.rotated(j*TAU/5)*rng.randf_range(1,3.5),shade)
		_dab(end,1,Color("fffef1"))

func _spike(tip: Vector2) -> void:
	for i in 28:
		var t := i/27.0
		var p := tip + Vector2((tip.x-56)*0.26, -19)*(t-0.5)*2
		var side := -1 if i%2 else 1
		var end := p + Vector2(side*5,-7)*(0.5+sin(t*PI)*0.5)
		_line(p,p.lerp(end,1.7),Color(SEED[4]))
		_dab(end,2.3,Color(SEED[1]))
		_dab(end-Vector2(1,1),1.4,Color(SEED[5 if side < 0 else 3]))
