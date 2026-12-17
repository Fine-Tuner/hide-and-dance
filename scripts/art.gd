extends RefCounted
class_name Art
## 픽셀 아트를 코드로 그린다: 사람(옷 12벌 + 술래), 나무, 분수대, 노점, 벤치, 가로등, 꽃밭, 바닥 타일.

const OUTLINE := Color8(20, 16, 28)
const SKINS: Array[Color] = [Color8(255, 214, 170), Color8(236, 180, 130), Color8(196, 140, 96), Color8(255, 226, 196)]
const HAIRS: Array[Color] = [Color8(40, 30, 30), Color8(110, 66, 36), Color8(230, 190, 80), Color8(200, 80, 60), Color8(90, 90, 110), Color8(240, 240, 240)]
const SHIRTS: Array[Color] = [
	Color8(230, 72, 72), Color8(72, 140, 230), Color8(90, 200, 110), Color8(240, 200, 60),
	Color8(170, 100, 220), Color8(250, 140, 60), Color8(60, 200, 200), Color8(240, 240, 240),
	Color8(240, 120, 170), Color8(120, 120, 140), Color8(150, 220, 70), Color8(60, 70, 160),
]
const PANTS: Array[Color] = [Color8(50, 60, 100), Color8(80, 60, 50), Color8(40, 40, 50), Color8(110, 110, 120)]

static var _char_cache := {}
static var _tex_cache := {}


## 캐릭터 프레임 6장: [대기0, 대기1, 걷기0..3]. 16x24, 발이 (8, 23).
static func char_frames(outfit: int) -> Array[Texture2D]:
	if _char_cache.has(outfit):
		return _char_cache[outfit]
	var frames: Array[Texture2D] = []
	for f in 6:
		frames.append(ImageTexture.create_from_image(_draw_char(outfit, f)))
	_char_cache[outfit] = frames
	return frames


static func _draw_char(outfit: int, frame: int) -> Image:
	var img := Image.create(16, 24, false, Image.FORMAT_RGBA8)
	var seeker := outfit == GameServer.SEEKER_OUTFIT
	var skin: Color = SKINS[outfit % SKINS.size()]
	var hair: Color = HAIRS[(outfit * 7 + 1) % HAIRS.size()]
	var shirt: Color = SHIRTS[outfit % SHIRTS.size()]
	var pants: Color = PANTS[(outfit * 5 + 2) % PANTS.size()]
	if seeker:
		skin = SKINS[0]
		hair = Color8(40, 30, 30)
		shirt = Color8(40, 56, 120)
		pants = Color8(30, 34, 60)
	var bob := 1 if frame == 1 else 0
	var walk := frame - 2 # -1이면 걷기 아님
	# 다리
	var l_off := 0
	var r_off := 0
	if walk >= 0:
		l_off = [0, -1, 0, 1][walk]
		r_off = -l_off
	_rect(img, 5 + l_off, 18, 2, 5, pants)
	_rect(img, 9 + r_off, 18, 2, 5, pants)
	_rect(img, 5 + l_off, 22, 2, 1, OUTLINE.lightened(0.15))
	_rect(img, 9 + r_off, 22, 2, 1, OUTLINE.lightened(0.15))
	# 몸통
	_rect(img, 4, 11 + bob, 8, 7 - bob, shirt)
	_rect(img, 4, 11 + bob, 8, 1, shirt.lightened(0.25))
	_rect(img, 4, 17, 8, 1, shirt.darkened(0.25))
	# 팔
	var arm := 0
	if walk >= 0:
		arm = [1, 0, -1, 0][walk]
	_rect(img, 3, 12 + bob + arm, 1, 4, shirt.darkened(0.15))
	_rect(img, 12, 12 + bob - arm, 1, 4, shirt.darkened(0.15))
	_rect(img, 3, 16 + bob + arm, 1, 1, skin)
	_rect(img, 12, 16 + bob - arm, 1, 1, skin)
	# 머리
	_rect(img, 5, 4 + bob, 6, 7, skin)
	_rect(img, 4, 5 + bob, 8, 5, skin)
	_rect(img, 4, 3 + bob, 8, 3, hair)
	_rect(img, 5, 2 + bob, 6, 1, hair)
	_rect(img, 4, 6 + bob, 1, 3, hair)
	_rect(img, 11, 6 + bob, 1, 2, hair)
	# 눈(오른쪽 보기 기준)
	img.set_pixel(8, 7 + bob, OUTLINE)
	img.set_pixel(10, 7 + bob, OUTLINE)
	img.set_pixel(9, 9 + bob, skin.darkened(0.3))
	if seeker:
		# 빨간 모자와 배지
		_rect(img, 3, 2 + bob, 10, 3, Color8(220, 50, 60))
		_rect(img, 9, 4 + bob, 4, 1, Color8(150, 30, 40))
		img.set_pixel(6, 3 + bob, Color8(255, 230, 120))
		img.set_pixel(6, 13 + bob, Color8(255, 220, 80))
		img.set_pixel(7, 13 + bob, Color8(255, 220, 80))
	_outline(img)
	return img


static func _rect(img: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			if xx >= 0 and yy >= 0 and xx < img.get_width() and yy < img.get_height():
				img.set_pixel(xx, yy, c)


static func _outline(img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var src := img.duplicate() as Image
	for y in h:
		for x in w:
			if src.get_pixel(x, y).a > 0.0:
				continue
			var near := false
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q := Vector2i(x, y) + d
				if q.x >= 0 and q.y >= 0 and q.x < w and q.y < h and src.get_pixel(q.x, q.y).a > 0.0:
					near = true
			if near:
				img.set_pixel(x, y, OUTLINE)


## 그림자 타원 10x4
static func shadow() -> Texture2D:
	if _tex_cache.has("shadow"):
		return _tex_cache["shadow"]
	var img := Image.create(12, 5, false, Image.FORMAT_RGBA8)
	for y in 5:
		for x in 12:
			var d := pow((x - 5.5) / 6.0, 2) + pow((y - 2.0) / 2.5, 2)
			if d < 1.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0.35))
	var t := ImageTexture.create_from_image(img)
	_tex_cache["shadow"] = t
	return t


# ------------------------------------------------------------ 바닥

static func grass_tile() -> Texture2D:
	return _cached("grass", func() -> Image:
		var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		img.fill(Color8(30, 58, 46))
		for _i in 70:
			var x := rng.randi_range(0, 31)
			var y := rng.randi_range(0, 31)
			img.set_pixel(x, y, Color8(40, 76, 56) if rng.randf() < 0.6 else Color8(24, 46, 38))
		for _i in 10:
			var x := rng.randi_range(0, 31)
			var y := rng.randi_range(1, 31)
			img.set_pixel(x, y, Color8(60, 104, 70))
			img.set_pixel(x, y - 1, Color8(52, 92, 64))
		return img)


static func stone_tile() -> Texture2D:
	return _cached("stone", func() -> Image:
		var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		img.fill(Color8(92, 88, 104))
		for x in 16:
			img.set_pixel(x, 0, Color8(66, 62, 80))
			img.set_pixel(x, 8, Color8(66, 62, 80))
		for y in 8:
			img.set_pixel(0, y, Color8(66, 62, 80))
			img.set_pixel(8, y + 8, Color8(66, 62, 80))
		for x in range(1, 16):
			img.set_pixel(x, 1, Color8(110, 106, 124))
			img.set_pixel(x, 9, Color8(110, 106, 124))
		return img)


# ------------------------------------------------------------ 소품. 발(origin)이 이미지 아래 가운데.

static func prop(kind: int, seed_v: int) -> Texture2D:
	var key := "prop_%d_%d" % [kind, seed_v % 4]
	return _cached(key, func() -> Image:
		match kind:
			MapData.Kind.TREE: return _tree(seed_v)
			MapData.Kind.FOUNTAIN: return _fountain()
			MapData.Kind.STALL: return _stall(seed_v)
			MapData.Kind.BENCH: return _bench()
			MapData.Kind.LAMP: return _lamp()
			_: return _flowers(seed_v)
	)


static func _cached(key: String, maker: Callable) -> Texture2D:
	if _tex_cache.has(key):
		return _tex_cache[key]
	var img: Image = maker.call()
	var t := ImageTexture.create_from_image(img)
	_tex_cache[key] = t
	return t


static func _disc(img: Image, cx: float, cy: float, r: float, c: Color) -> void:
	for y in img.get_height():
		for x in img.get_width():
			if Vector2(x + 0.5 - cx, (y + 0.5 - cy) * 1.1).length() <= r:
				img.set_pixel(x, y, c)


static func _tree(seed_v: int) -> Image:
	var img := Image.create(30, 40, false, Image.FORMAT_RGBA8)
	var greens: Array[Color] = [Color8(22, 70, 50), Color8(30, 96, 60), Color8(44, 126, 70), Color8(80, 160, 80)]
	if seed_v % 4 == 1:
		greens = [Color8(70, 40, 60), Color8(120, 60, 90), Color8(190, 100, 140), Color8(240, 170, 200)] # 벚꽃
	_rect(img, 13, 26, 4, 13, Color8(84, 54, 40))
	_rect(img, 13, 26, 1, 13, Color8(110, 74, 52))
	_disc(img, 15, 17, 13, greens[0])
	_disc(img, 14, 15, 11, greens[1])
	_disc(img, 12, 12, 8, greens[2])
	_disc(img, 10, 9, 3.5, greens[3])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v * 31 + 5
	for _i in 18:
		var x := rng.randi_range(4, 25)
		var y := rng.randi_range(5, 27)
		if img.get_pixel(x, y).a > 0 and y < 27:
			img.set_pixel(x, y, greens[rng.randi_range(0, 3)])
	_outline(img)
	return img


static func _fountain() -> Image:
	var img := Image.create(64, 44, false, Image.FORMAT_RGBA8)
	_disc(img, 32, 30, 30, Color8(70, 66, 84))
	_disc(img, 32, 29, 27, Color8(112, 108, 128))
	_disc(img, 32, 29, 23, Color8(40, 90, 150))
	_disc(img, 32, 28, 20, Color8(60, 130, 200))
	_rect(img, 29, 6, 6, 22, Color8(140, 136, 156))
	_rect(img, 29, 6, 2, 22, Color8(170, 166, 186))
	_disc(img, 32, 6, 6, Color8(120, 190, 240))
	_disc(img, 31, 5, 3, Color8(220, 245, 255))
	for i in 6:
		img.set_pixel(18 + i * 5, 26 + (i % 2), Color8(200, 235, 255))
	_outline(img)
	return img


static func _stall(seed_v: int) -> Image:
	var img := Image.create(44, 36, false, Image.FORMAT_RGBA8)
	var cols: Array[Color] = [Color8(230, 70, 70), Color8(60, 150, 230), Color8(240, 190, 50), Color8(120, 200, 90)]
	var c: Color = cols[seed_v % cols.size()]
	# 기둥과 카운터
	_rect(img, 3, 12, 2, 22, Color8(90, 60, 44))
	_rect(img, 39, 12, 2, 22, Color8(90, 60, 44))
	_rect(img, 2, 24, 40, 10, Color8(130, 88, 60))
	_rect(img, 2, 24, 40, 2, Color8(170, 120, 80))
	# 줄무늬 차양
	for x in 42:
		for y in 10:
			var on := (x / 5) % 2 == 0
			img.set_pixel(x + 1, y + 3, c if on else Color8(245, 240, 230))
	for x in range(1, 43, 5):
		_rect(img, x, 13, 3, 2, c.darkened(0.2))
	# 랜턴 불빛
	img.set_pixel(10, 16, Color8(255, 220, 120))
	img.set_pixel(22, 16, Color8(255, 220, 120))
	img.set_pixel(34, 16, Color8(255, 220, 120))
	_outline(img)
	return img


static func _bench() -> Image:
	var img := Image.create(24, 12, false, Image.FORMAT_RGBA8)
	_rect(img, 2, 2, 20, 3, Color8(150, 100, 60))
	_rect(img, 2, 6, 20, 2, Color8(130, 86, 52))
	_rect(img, 3, 8, 2, 4, Color8(60, 50, 50))
	_rect(img, 19, 8, 2, 4, Color8(60, 50, 50))
	_outline(img)
	return img


static func _lamp() -> Image:
	var img := Image.create(12, 34, false, Image.FORMAT_RGBA8)
	_rect(img, 5, 8, 2, 25, Color8(50, 50, 64))
	_rect(img, 3, 32, 6, 2, Color8(40, 40, 52))
	_rect(img, 2, 2, 8, 6, Color8(255, 226, 140))
	_rect(img, 4, 3, 4, 3, Color8(255, 250, 220))
	_rect(img, 1, 1, 10, 1, Color8(50, 50, 64))
	_outline(img)
	return img


static func _flowers(seed_v: int) -> Image:
	var img := Image.create(62, 20, false, Image.FORMAT_RGBA8)
	_rect(img, 1, 2, 60, 17, Color8(90, 64, 48))
	_rect(img, 2, 3, 58, 15, Color8(46, 96, 56))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var pet: Array[Color] = [Color8(255, 110, 140), Color8(255, 220, 90), Color8(170, 140, 255), Color8(255, 255, 255)]
	for _i in 40:
		var x := rng.randi_range(3, 58)
		var y := rng.randi_range(4, 16)
		img.set_pixel(x, y, pet[rng.randi_range(0, 3)])
	_outline(img)
	return img


## 술래 시야 효과용 원형 빛
static func light_blob() -> Texture2D:
	return _cached("light", func() -> Image:
		var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			for x in 64:
				var d := Vector2(x - 31.5, y - 31.5).length() / 32.0
				if d < 1.0:
					var a := pow(1.0 - d, 2.0)
					a = floor(a * 4.0) / 4.0 # 픽셀 계단
					img.set_pixel(x, y, Color(1.0, 0.85, 0.55, a * 0.55))
		return img)


## 땀방울 3x4
static func sweat() -> Texture2D:
	return _cached("sweat", func() -> Image:
		var img := Image.create(3, 4, false, Image.FORMAT_RGBA8)
		img.set_pixel(1, 0, Color8(160, 220, 255))
		for x in 3:
			img.set_pixel(x, 1, Color8(160, 220, 255))
			img.set_pixel(x, 2, Color8(110, 180, 240))
		img.set_pixel(1, 3, Color8(80, 140, 210))
		return img)
