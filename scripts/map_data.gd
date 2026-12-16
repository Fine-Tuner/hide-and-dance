extends RefCounted
class_name MapData
## 밤 축제 광장 맵. 서버와 클라이언트가 같은 시드로 똑같이 만든다.

const WORLD := Vector2(1280, 800)
const CENTER := Vector2(640, 400)
const PLAZA_R := 150.0
const PATH_H := Rect2(0, 380, 1280, 40)
const PATH_V := Rect2(620, 0, 40, 800)
const CHAR_R := 5.0

enum Kind { TREE, FOUNTAIN, STALL, BENCH, LAMP, FLOWERS }

## 각 장애물: {"kind": Kind, "pos": Vector2(발 위치), "solid": Rect2(충돌 영역), "seed": int}
static var _cache: Array = []


static func obstacles() -> Array:
	if not _cache.is_empty():
		return _cache
	var list: Array = []
	# 분수대(광장 중앙)
	list.append({"kind": Kind.FOUNTAIN, "pos": CENTER + Vector2(0, 14), "solid": Rect2(CENTER.x - 26, CENTER.y - 6, 52, 22), "seed": 0})
	# 노점 텐트: 길을 따라
	var stalls: Array[Vector2] = [
		Vector2(250, 372), Vector2(420, 372), Vector2(880, 372), Vector2(1050, 372),
		Vector2(250, 466), Vector2(1050, 466), Vector2(600, 150), Vector2(700, 690),
	]
	var i := 0
	for p: Vector2 in stalls:
		list.append({"kind": Kind.STALL, "pos": p, "solid": Rect2(p.x - 20, p.y - 10, 40, 12), "seed": i})
		i += 1
	# 벤치: 광장 둘레
	for k in 8:
		var a := TAU * (float(k) + 0.5) / 8.0
		var p := CENTER + Vector2(cos(a), sin(a)) * (PLAZA_R - 18)
		list.append({"kind": Kind.BENCH, "pos": p, "solid": Rect2(p.x - 10, p.y - 4, 20, 6), "seed": k})
	# 가로등
	var lamps: Array[Vector2] = [
		Vector2(150, 372), Vector2(530, 372), Vector2(760, 372), Vector2(1170, 372),
		Vector2(612, 120), Vector2(668, 270), Vector2(612, 560), Vector2(668, 720),
		Vector2(330, 470), Vector2(950, 470),
	]
	for p: Vector2 in lamps:
		list.append({"kind": Kind.LAMP, "pos": p, "solid": Rect2(p.x - 2, p.y - 3, 4, 4), "seed": 0})
	# 꽃밭
	var beds: Array[Rect2] = [Rect2(470, 230, 60, 18), Rect2(750, 230, 60, 18), Rect2(470, 552, 60, 18), Rect2(750, 552, 60, 18)]
	for r: Rect2 in beds:
		list.append({"kind": Kind.FLOWERS, "pos": r.position + Vector2(r.size.x * 0.5, r.size.y), "solid": r, "seed": int(r.position.x)})
	# 나무: 고정 시드로 흩뿌린다
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261216
	var trees: Array[Vector2] = []
	var tries := 0
	while trees.size() < 46 and tries < 4000:
		tries += 1
		var p := Vector2(rng.randf_range(30, WORLD.x - 30), rng.randf_range(40, WORLD.y - 20))
		if PATH_H.grow(26).has_point(p) or PATH_V.grow(26).has_point(p):
			continue
		if p.distance_to(CENTER) < PLAZA_R + 30:
			continue
		var ok := true
		for t: Vector2 in trees:
			if t.distance_to(p) < 58:
				ok = false
				break
		if ok:
			for o: Dictionary in list:
				var s: Rect2 = o["solid"]
				if s.grow(30).has_point(p):
					ok = false
					break
		if ok:
			trees.append(p)
	i = 0
	for p: Vector2 in trees:
		list.append({"kind": Kind.TREE, "pos": p, "solid": Rect2(p.x - 4, p.y - 4, 8, 6), "seed": i})
		i += 1
	_cache = list
	return list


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


static func random_free_point(rng: RandomNumberGenerator) -> Vector2:
	for _i in 200:
		var p := Vector2(rng.randf_range(20, WORLD.x - 20), rng.randf_range(34, WORLD.y - 14))
		if is_free(p):
			return p
	return CENTER + Vector2(0, 60)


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
