extends RefCounted
class_name MapData
## 밤 축제 광장 맵. 라운드마다 시드로 새로 만든다. 서버와 클라이언트가 같은 시드로 똑같이 만든다.

const WORLD := Vector2(1280, 800)
const CHAR_R := 5.0

enum Kind { TREE, FOUNTAIN, STALL, BENCH, LAMP, FLOWERS }

static var map_seed := 1
static var _cache: Array = []
static var _paths: Array[Rect2] = []
static var center := Vector2(640, 400) ## 광장(분수대) 중심
static var plaza_r := 140.0


## 새 맵. 시드가 같으면 어디서 만들어도 같은 맵이다.
static func set_seed(s: int) -> void:
	map_seed = s
	_cache.clear()
	_lights.clear()
	_paths.clear()


static func paths() -> Array[Rect2]:
	obstacles()
	return _paths


## 각 장애물: {"kind": Kind, "pos": Vector2(발 위치), "solid": Rect2(충돌 영역), "seed": int}
static func obstacles() -> Array:
	if not _cache.is_empty():
		return _cache
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed
	var list: Array = []
	# 길: 가로 1~2줄, 세로 1~2줄. 첫 교차로가 광장
	_paths.clear()
	var hs: Array[float] = [rng.randf_range(200.0, 600.0)]
	if rng.randf() < 0.5:
		var y2 := rng.randf_range(120.0, 680.0)
		if absf(y2 - hs[0]) > 220.0:
			hs.append(y2)
	var vs: Array[float] = [rng.randf_range(300.0, 980.0)]
	if rng.randf() < 0.6:
		var x2 := rng.randf_range(140.0, 1140.0)
		if absf(x2 - vs[0]) > 320.0:
			vs.append(x2)
	for y in hs:
		_paths.append(Rect2(0, roundf(y) - 20, WORLD.x, 40))
	for x in vs:
		_paths.append(Rect2(roundf(x) - 20, 0, 40, WORLD.y))
	center = Vector2(roundf(vs[0]), roundf(hs[0]))
	plaza_r = rng.randf_range(115.0, 150.0)
	# 분수대
	list.append({"kind": Kind.FOUNTAIN, "pos": center + Vector2(0, 14), "solid": Rect2(center.x - 26, center.y - 6, 52, 22), "seed": 0})
	# 벤치: 광장 둘레
	var nb := rng.randi_range(5, 8)
	var off := rng.randf() * TAU
	for k in nb:
		var a := off + TAU * float(k) / float(nb)
		var p := (center + Vector2(cos(a), sin(a)) * (plaza_r - 18)).round()
		list.append({"kind": Kind.BENCH, "pos": p, "solid": Rect2(p.x - 10, p.y - 4, 20, 6), "seed": k})
	var place := func(kind: int, p: Vector2, solid: Rect2, sd: int, gap: float) -> bool:
		if p.x < 30 or p.y < 40 or p.x > WORLD.x - 30 or p.y > WORLD.y - 20:
			return false
		if p.distance_to(center) < plaza_r + 10:
			return false
		for o: Dictionary in list:
			var r: Rect2 = o["solid"]
			if r.grow(gap).intersects(solid):
				return false
		list.append({"kind": kind, "pos": p, "solid": solid, "seed": sd})
		return true
	# 노점: 길 가장자리
	var want := rng.randi_range(6, 9)
	var tries := 0
	var made := 0
	while made < want and tries < 300:
		tries += 1
		var path: Rect2 = _paths[rng.randi_range(0, _paths.size() - 1)]
		var p := Vector2.ZERO
		if path.size.x > path.size.y:
			p = Vector2(rng.randf_range(60, WORLD.x - 60), path.position.y - 8 if rng.randf() < 0.5 else path.end.y + 46)
		else:
			p = Vector2(path.position.x - 26 if rng.randf() < 0.5 else path.end.x + 26, rng.randf_range(80, WORLD.y - 40))
		p = p.round()
		if place.call(Kind.STALL, p, Rect2(p.x - 20, p.y - 10, 40, 12), made, 24.0):
			made += 1
	# 가로등: 길 가장자리 위주 + 공원 속 몇 개
	want = rng.randi_range(9, 13)
	tries = 0
	made = 0
	while made < want and tries < 400:
		tries += 1
		var p := Vector2.ZERO
		if made < want - 3:
			var path: Rect2 = _paths[rng.randi_range(0, _paths.size() - 1)]
			if path.size.x > path.size.y:
				p = Vector2(rng.randf_range(40, WORLD.x - 40), path.position.y - 6 if rng.randf() < 0.5 else path.end.y + 30)
			else:
				p = Vector2(path.position.x - 8 if rng.randf() < 0.5 else path.end.x + 8, rng.randf_range(60, WORLD.y - 30))
		else:
			p = Vector2(rng.randf_range(60, WORLD.x - 60), rng.randf_range(70, WORLD.y - 30))
		p = p.round()
		if place.call(Kind.LAMP, p, Rect2(p.x - 2, p.y - 3, 4, 4), 0, 90.0):
			made += 1
	# 꽃밭
	want = rng.randi_range(3, 6)
	tries = 0
	made = 0
	while made < want and tries < 200:
		tries += 1
		var r := Rect2(roundf(rng.randf_range(40, WORLD.x - 100)), roundf(rng.randf_range(60, WORLD.y - 40)), 60, 18)
		if _on_path(r.grow(6)):
			continue
		if place.call(Kind.FLOWERS, r.position + Vector2(r.size.x * 0.5, r.size.y), r, int(r.position.x), 30.0):
			made += 1
	# 나무
	want = rng.randi_range(36, 52)
	tries = 0
	made = 0
	while made < want and tries < 4000:
		tries += 1
		var p := Vector2(rng.randf_range(30, WORLD.x - 30), rng.randf_range(40, WORLD.y - 20)).round()
		var trunk := Rect2(p.x - 4, p.y - 4, 8, 6)
		if _on_path(trunk.grow(24)):
			continue
		if place.call(Kind.TREE, p, trunk, made, 44.0):
			made += 1
	_cache = list
	return list


static func _on_path(r: Rect2) -> bool:
	for p: Rect2 in _paths:
		if p.intersects(r):
			return true
	return false


## 캐릭터 원(반지름 CHAR_R)을 장애물 밖, 월드 안으로 밀어낸다.
static func resolve(p: Vector2) -> Vector2:
	var q := p
	for o: Dictionary in obstacles():
		var r: Rect2 = o["solid"]
		var grown := r.grow(CHAR_R)
		if grown.has_point(q):
			var left := q.x - grown.position.x
			var right := grown.end.x - q.x
			var top := q.y - grown.position.y
			var bottom := grown.end.y - q.y
			var m := minf(minf(left, right), minf(top, bottom))
			if m == left:
				q.x = grown.position.x
			elif m == right:
				q.x = grown.end.x
			elif m == top:
				q.y = grown.position.y
			else:
				q.y = grown.end.y
	q.x = clampf(q.x, 10.0, WORLD.x - 10.0)
	q.y = clampf(q.y, 24.0, WORLD.y - 6.0)
	return q


static func is_free(p: Vector2) -> bool:
	if p.x < 16 or p.y < 30 or p.x > WORLD.x - 16 or p.y > WORLD.y - 10:
		return false
	for o: Dictionary in obstacles():
		var r: Rect2 = o["solid"]
		if r.grow(CHAR_R + 3).has_point(p):
			return false
	return true


## 총알을 막는 것(나무 기둥, 노점, 분수대, 가로등, 벤치)이 이 점에 있나
static func blocks_bullet(p: Vector2) -> bool:
	for o: Dictionary in obstacles():
		if int(o["kind"]) == Kind.FLOWERS:
			continue
		var r: Rect2 = o["solid"]
		if r.has_point(p):
			return true
	return false


static func random_free_point(rng: RandomNumberGenerator) -> Vector2:
	for _i in 200:
		var p := Vector2(rng.randf_range(20, WORLD.x - 20), rng.randf_range(34, WORLD.y - 14))
		if is_free(p):
			return p
	return center + Vector2(0, 60)


static func random_point_near(rng: RandomNumberGenerator, from: Vector2, rmin: float, rmax: float) -> Vector2:
	for _i in 30:
		var a := rng.randf() * TAU
		var p := from + Vector2(cos(a), sin(a)) * rng.randf_range(rmin, rmax)
		if is_free(p):
			return p
	return random_free_point(rng)


# ---------------------------------------------------------------- 밤 조명과 술래 시야
# 서버(판정)와 클라이언트(어둠 셰이더)가 같은 값을 쓴다.

const NEAR_R := 34.0 # 술래 발밑: 몸 주변은 항상 보인다
const CONE_RANGE := 165.0 # 손전등 거리
const CONE_HALF := 0.6 # 손전등 반각(라디안, 약 34도)

static var _lights: Array = []


## 밝은 곳 목록: [Vector2 위치, 반지름]. 가로등·노점·분수대 둘레는 누구나 보인다.
static func lights() -> Array:
	if not _lights.is_empty():
		return _lights
	var list: Array = []
	for o: Dictionary in obstacles():
		var p: Vector2 = o["pos"]
		match int(o["kind"]):
			Kind.LAMP:
				list.append([p + Vector2(0, -4), 54.0])
			Kind.STALL:
				list.append([p + Vector2(0, 4), 40.0])
			Kind.FOUNTAIN:
				list.append([p, 46.0])
	_lights = list
	return list


static func is_lit(p: Vector2) -> bool:
	for l: Array in lights():
		if p.distance_to(l[0]) < float(l[1]) * 0.85:
			return true
	return false


## 술래가 이 위치를 또렷하게 볼 수 있나 (손전등 원뿔, 발밑, 조명 아래)
static func seeker_sees(seeker_pos: Vector2, aim: float, p: Vector2) -> bool:
	var d := p - seeker_pos
	var dist := d.length()
	if dist < NEAR_R:
		return true
	if dist < CONE_RANGE * 0.92 and absf(angle_difference(aim, d.angle())) < CONE_HALF * 0.92:
		return true
	return is_lit(p)
