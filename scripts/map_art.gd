extends RefCounted
class_name MapArt
## 격자 맵을 한 장의 그림으로 굽는다: 바닥(테마별), 길, 광장, 물, 벽(앞면 입체), 수풀 덮개.

const T := MapData.TILE


static func _img() -> Image:
	return Image.create(T, T, false, Image.FORMAT_RGBA8)


static func _noise(img: Image, rng: RandomNumberGenerator, cols: Array, count: int) -> void:
	for _i in count:
		img.set_pixel(rng.randi_range(0, T - 1), rng.randi_range(0, T - 1), cols[rng.randi_range(0, cols.size() - 1)])


## 바닥 타일 (테마별), variant로 살짝 다르게
static func floor_tile(kind: String, variant: int) -> Image:
	var img := _img()
	var rng := RandomNumberGenerator.new()
	rng.seed = variant * 31 + kind.hash()
	match kind:
		"stone":
			img.fill(Color8(96, 92, 104))
			_noise(img, rng, [Color8(86, 82, 94), Color8(108, 104, 116)], 30)
			for x in T:
				img.set_pixel(x, 0, Color8(74, 70, 82))
			for y in T:
				img.set_pixel(0 if variant % 2 == 0 else 8, y, Color8(74, 70, 82))
		"tile":
			img.fill(Color8(176, 172, 160))
			for i in T:
				img.set_pixel(i, 0, Color8(140, 136, 126))
				img.set_pixel(0, i, Color8(140, 136, 126))
			_noise(img, rng, [Color8(168, 164, 152), Color8(186, 182, 170)], 12)
		"sand":
			img.fill(Color8(214, 190, 140))
			_noise(img, rng, [Color8(198, 172, 122), Color8(228, 208, 162), Color8(190, 164, 116)], 40)
		"asphalt":
			img.fill(Color8(70, 70, 78))
			_noise(img, rng, [Color8(60, 60, 68), Color8(84, 84, 92)], 40)
		"wood":
			img.fill(Color8(132, 92, 60))
			for y in range(0, T, 4):
				for x in T:
					img.set_pixel(x, y, Color8(104, 70, 44))
			_noise(img, rng, [Color8(120, 82, 52), Color8(146, 104, 70)], 16)
		_:
			img.fill(Color8(44, 84, 58))
			_noise(img, rng, [Color8(56, 100, 66), Color8(36, 70, 50), Color8(70, 120, 76)], 46)
	return img


static func path_tile(variant: int) -> Image:
	var img := _img()
	img.fill(Color8(150, 140, 120))
	var rng := RandomNumberGenerator.new()
	rng.seed = variant
	_noise(img, rng, [Color8(136, 126, 106), Color8(162, 152, 132)], 30)
	for x in T:
		img.set_pixel(x, 7 if variant % 2 == 0 else 15, Color8(120, 110, 94))
	return img


static func plaza_tile(variant: int) -> Image:
	var img := _img()
	img.fill(Color8(188, 180, 164))
	for i in T:
		img.set_pixel(i, 0, Color8(160, 152, 136))
		img.set_pixel(0, i, Color8(160, 152, 136))
		img.set_pixel(i, 8, Color8(170, 162, 146))
		img.set_pixel(8, i, Color8(170, 162, 146))
	if variant % 5 == 0:
		img.set_pixel(4, 4, Color8(150, 142, 128))
	return img


static func water_tile(tx: int, ty: int) -> Image:
	var img := _img()
	img.fill(Color8(40, 92, 156))
	var rng := RandomNumberGenerator.new()
	rng.seed = tx * 977 + ty * 131
	for _i in 3:
		var x := rng.randi_range(0, T - 5)
		var y := rng.randi_range(1, T - 2)
		for k in 4:
			img.set_pixel(x + k, y, Color8(110, 170, 220))
	_noise(img, rng, [Color8(34, 80, 140), Color8(52, 108, 172)], 18)
	return img


## 벽 윗면/앞면 색 (테마별)
static func wall_colors(kind: String) -> Array:
	match kind:
		"palace":
			return [Color8(70, 74, 86), Color8(56, 60, 70), Color8(150, 46, 40), Color8(110, 30, 28)] # 기와 지붕, 붉은 기둥 벽
		"station":
			return [Color8(52, 56, 66), Color8(40, 44, 52), Color8(214, 214, 206), Color8(170, 170, 162)]
		"rock":
			return [Color8(96, 92, 84), Color8(78, 74, 68), Color8(120, 114, 104), Color8(88, 84, 76)]
		"hotel":
			return [Color8(196, 186, 164), Color8(170, 160, 140), Color8(92, 130, 170), Color8(70, 100, 136)]
		_:
			return [Color8(104, 100, 108), Color8(86, 82, 90), Color8(150, 96, 74), Color8(118, 72, 56)] # 건물: 콘크리트 옥상, 벽돌


static func wall_tile(kind: String, front: bool, tx: int, ty: int) -> Image:
	var img := _img()
	var c: Array = wall_colors(kind)
	img.fill(c[0])
	var rng := RandomNumberGenerator.new()
	rng.seed = tx * 53 + ty * 17
	_noise(img, rng, [c[1]], 14)
	if kind == "palace":
		for y in range(2, T, 4):
			for x in T:
				img.set_pixel(x, y, c[1])
	if front:
		# 아래쪽 6px: 벽 앞면(입체감)
		for y in range(T - 7, T):
			for x in T:
				img.set_pixel(x, y, c[2] if y < T - 1 else c[3])
		match kind:
			"building", "hotel":
				if (tx + ty) % 2 == 0:
					for y in range(T - 6, T - 2):
						for x in range(4, 11):
							img.set_pixel(x, y, Color8(240, 220, 130) if kind == "building" else Color8(180, 220, 250))
			"palace":
				for x in [1, 14]:
					for y in range(T - 7, T):
						img.set_pixel(x, y, Color8(90, 24, 22))
			"station":
				for x in range(0, T, 4):
					for y in range(T - 7, T):
						img.set_pixel(x, y, Color8(186, 186, 178))
	# 윗선
	for x in T:
		img.set_pixel(x, 0, c[1].darkened(0.2))
	return img


## 지도 전체를 한 장으로
static func bake_ground() -> ImageTexture:
	var w := MapData.cols * T
	var h := MapData.rows * T
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var floors: Array[Image] = []
	for v in 4:
		floors.append(floor_tile(MapData.floor_kind, v))
	var paths: Array[Image] = [path_tile(0), path_tile(1)]
	var plazas: Array[Image] = [plaza_tile(0), plaza_tile(1), plaza_tile(5)]
	var wall_top := {}
	var src := Rect2i(0, 0, T, T)
	for y in MapData.rows:
		for x in MapData.cols:
			var c := MapData.tile(x, y)
			var at := Vector2i(x * T, y * T)
			match c:
				"#":
					var front := MapData.tile(x, y + 1) != "#"
					var v := (x + y) % 4
					var key := "%s%d" % ["f" if front else "t", v]
					if not wall_top.has(key):
						wall_top[key] = wall_tile(MapData.wall_kind, front, v, v * 3)
					img.blit_rect(wall_top[key], src, at)
				"w":
					var wk := "w%d" % ((x * 3 + y * 5) % 4)
					if not wall_top.has(wk):
						wall_top[wk] = water_tile(x % 4, y % 4 + 7)
					img.blit_rect(wall_top[wk], src, at)
				"=":
					img.blit_rect(paths[(x + y) % 2], src, at)
				":":
					img.blit_rect(plazas[(x * 3 + y) % 3], src, at)
				_:
					img.blit_rect(floors[(x * 7 + y * 3) % 4], src, at)
			# 물가 테두리
			if c != "w" and c != "#" and MapData.tile(x, y - 1) == "w":
				for k in T:
					img.set_pixel(x * T + k, y * T, Color8(220, 230, 240))
	return ImageTexture.create_from_image(img)


## 수풀 덮개: 캐릭터 위에 그려서 속에 있는 사람을 가린다
static func bake_bushes() -> ImageTexture:
	var w := MapData.cols * T
	var h := MapData.rows * T
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var greens: Array[Color] = [Color8(30, 86, 46), Color8(42, 110, 56), Color8(62, 138, 66), Color8(24, 70, 40)]
	for y in MapData.rows:
		for x in MapData.cols:
			if MapData.tile(x, y) != "%":
				continue
			var rng := RandomNumberGenerator.new()
			rng.seed = x * 4241 + y * 977
			# 잎 덩어리 몇 개: 위로 살짝 솟아 캐릭터 머리까지 덮는다
			for _b in 5:
				var cx := x * T + rng.randf_range(2, T - 2)
				var cy := y * T + rng.randf_range(0, T - 2)
				var r := rng.randf_range(5.0, 8.0)
				for dy in range(-int(r) - 6, int(r) + 1):
					for dx in range(-int(r), int(r) + 1):
						var px := int(cx) + dx
						var py := int(cy) + dy
						if px < 0 or py < 0 or px >= w or py >= h:
							continue
						var e := Vector2(dx, (dy + 3) * 1.3)
						if e.length() <= r:
							var g := greens[1]
							if dy < -r * 0.4:
								g = greens[2]
							elif dy > r * 0.4:
								g = greens[3]
							if rng.randf() < 0.08:
								g = greens[0]
							img.set_pixel(px, py, g)
	return ImageTexture.create_from_image(img)


## 벽을 가로 줄 단위로 묶은 사각형 목록 (빛 가림막용)
static func wall_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for y in MapData.rows:
		var x := 0
		while x < MapData.cols:
			if MapData.tile(x, y) == "#":
				var x0 := x
				while x < MapData.cols and MapData.tile(x, y) == "#":
					x += 1
				out.append(Rect2(x0 * T, y * T, (x - x0) * T, T))
			else:
				x += 1
	return out


## 원형 시야 빛 텍스처 (가장자리 부드럽게)
static func vision_light() -> Texture2D:
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var d := Vector2(x - size / 2.0 + 0.5, y - size / 2.0 + 0.5).length() / (size / 2.0)
			var a := clampf((1.0 - d) / 0.14, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)
