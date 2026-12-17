extends RefCounted
class_name MapData
## 격자(타일) 맵. maps/*.txt에서 한국 명소 테마 맵을 읽는다. 타일 16px.
## 서버와 클라이언트가 같은 시드로 같은 맵(+같은 좌우 반전)을 고른다.
##
## 타일: # 벽(이동·시야·총알 막음)  w 물(이동만 막음)  . 바닥  = 포장길  : 광장
##       % 수풀(들어가면 가까이 와야 보임)  T 나무  S 노점  B 벤치  L 가로등  f 화단  P 술래 시작점

const TILE := 16
const CHAR_R := 5.0
const VISION_R := 112.0 ## 어몽어스식 원형 시야 반경
const BUSH_R := 40.0 ## 수풀 속 가만히 있는 사람은 이 거리 안에서만 보인다
const MAP_FILES: Array[String] = ["gyeongbokgung", "hongdae", "gangnam_station", "haeundae", "namsan"]
const WALK := ".=:%P"

enum Kind { TREE, FOUNTAIN, STALL, BENCH, LAMP, FLOWERS }

static var map_seed := 1
static var world := Vector2(640, 384)
static var cols := 40
static var rows := 24
static var grid: PackedStringArray = []
static var map_name := "연습장"
static var map_desc := ""
static var floor_kind := "grass"
static var wall_kind := "building"
static var center := Vector2(320, 192) ## 술래 시작점
static var forced_map := "" ## 테스트용: 이 이름의 맵만 쓴다
static var _cache: Array = []
static var _walk_tiles: Array[Vector2i] = []
static var _bush_tiles: Array[Vector2i] = []
static var _hot_tiles: Array[Vector2i] = [] ## 명소(광장·노점 근처): NPC가 모여든다
static var _astar: AStarGrid2D

## 맵 파일이 하나도 없을 때(테스트 등) 쓰는 작은 기본 맵
const FALLBACK := """@name 연습장
@desc 기본 연습 맵
@floor grass
@wall building
########################################
#......%%%.......#.........====........#
#..T...%%%..L....#...S.....====..T.....#
#................#.........====........#
#.....####.......#....%%...====...%%...#
#.....####............%%...====...%%...#
#..........B..........................L#
#======================================#
#======================================#
#.......%%........####........T........#
#..T....%%........####.................#
#.................####......%%%..S.....#
#....L.......:::::::::::::..%%%........#
#............:::::P:::::::.............#
#..####......::::::::::::::......####..#
#..####..........................####..#
#.........S...##########...............#
#.............#........#....%%.....T...#
#..%%%..T.....#...ff...#....%%.........#
#..%%%........#........#...........L...#
#.............###....###...............#
#......B...................B...........#
#......................................#
########################################"""


## 새 라운드 맵: 시드로 테마와 좌우 반전을 고른다
static func set_seed(s: int) -> void:
	map_seed = s
	_cache.clear()
	_walk_tiles.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = s
	var texts: Array[String] = []
	for f in MAP_FILES:
		if forced_map != "" and f != forced_map:
			continue
		var path := "res://maps/%s.txt" % f
		if FileAccess.file_exists(path):
			texts.append(FileAccess.get_file_as_string(path))
	var text := FALLBACK if texts.is_empty() else texts[rng.randi_range(0, texts.size() - 1)]
	_parse(text, rng.randf() < 0.5)


static func _parse(text: String, mirror: bool) -> void:
	var lines: PackedStringArray = []
	map_name = "맵"
	map_desc = ""
	floor_kind = "grass"
	wall_kind = "building"
	for raw in text.split("\n"):
		var line := raw.strip_edges(false, true)
		if line.begins_with("@"):
			var sp := line.find(" ")
			var key := line.substr(1, sp - 1) if sp > 0 else line.substr(1)
			var val := line.substr(sp + 1).strip_edges() if sp > 0 else ""
			match key:
				"name": map_name = val
				"desc": map_desc = val
				"floor": floor_kind = val
				"wall": wall_kind = val
			continue
		if line.is_empty():
			continue
		lines.append(line)
	var w := 0
	for l in lines:
		w = maxi(w, l.length())
	grid = PackedStringArray()
	for l in lines:
		var row := l.rpad(w, "#")
		if mirror:
			row = row.reverse()
		grid.append(row)
	cols = w
	rows = grid.size()
	world = Vector2(cols * TILE, rows * TILE)
	center = world * 0.5
	for y in rows:
		var x := grid[y].find("P")
		if x >= 0:
			center = Vector2(x * TILE + TILE * 0.5, y * TILE + TILE * 0.5)
	_walk_tiles.clear()
	_bush_tiles.clear()
	_hot_tiles.clear()
	_astar = null
	for y in rows:
		for x in cols:
			var c := grid[y][x]
			if not WALK.contains(c):
				continue
			_walk_tiles.append(Vector2i(x, y))
			if c == "%":
				_bush_tiles.append(Vector2i(x, y))
			var hot := c == ":"
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n := tile(x + d.x, y + d.y)
				if n == "S" or n == "L" or n == "B":
					hot = true
			if hot:
				_hot_tiles.append(Vector2i(x, y))


static func ensure() -> void:
	if grid.is_empty():
		set_seed(map_seed)


static func tile(tx: int, ty: int) -> String:
	if tx < 0 or ty < 0 or tx >= cols or ty >= rows:
		return "#"
	return grid[ty][tx]


static func tile_at(p: Vector2) -> String:
	return tile(floori(p.x / TILE), floori(p.y / TILE))


static func blocks_move(c: String) -> bool:
	return not WALK.contains(c)


static func blocks_sight(c: String) -> bool:
	return c == "#"


static func blocks_bullet_tile(c: String) -> bool:
	return c == "#" or c == "T" or c == "S" or c == "B" or c == "L"


## 소품 목록 (그림용): {"kind", "pos"(발 위치), "seed"}
static func obstacles() -> Array:
	ensure()
	if not _cache.is_empty():
		return _cache
	var list: Array = []
	for y in rows:
		for x in cols:
			var c := grid[y][x]
			var k := -1
			match c:
				"T": k = Kind.TREE
				"S": k = Kind.STALL
				"B": k = Kind.BENCH
				"L": k = Kind.LAMP
				"f": k = Kind.FLOWERS
			if k >= 0:
				list.append({"kind": k, "pos": Vector2(x * TILE + TILE * 0.5, y * TILE + TILE - 1), "seed": x * 7 + y * 13})
	_cache = list
	return list


static func lights() -> Array:
	var out: Array = []
	for o: Dictionary in obstacles():
		if int(o["kind"]) == Kind.LAMP:
			out.append([o["pos"], 48.0])
	return out


## 캐릭터 원을 막힌 타일 밖으로 밀어낸다 (모서리에서 미끄러진다)
static func resolve(p: Vector2) -> Vector2:
	ensure()
	var q := p
	for _pass in 2:
		var tx := floori(q.x / TILE)
		var ty := floori(q.y / TILE)
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var cx := tx + dx
				var cy := ty + dy
				if not blocks_move(tile(cx, cy)):
					continue
				var r := Rect2(cx * TILE, cy * TILE, TILE, TILE)
				var closest := Vector2(clampf(q.x, r.position.x, r.end.x), clampf(q.y, r.position.y, r.end.y))
				var d := q - closest
				var dist := d.length()
				if dist >= CHAR_R:
					continue
				if dist < 0.001:
					# 중심이 타일 안: 가장 가까운 변으로 꺼낸다
					var left := q.x - r.position.x
					var right := r.end.x - q.x
					var top := q.y - r.position.y
					var bottom := r.end.y - q.y
					var m := minf(minf(left, right), minf(top, bottom))
					if m == left:
						q.x = r.position.x - CHAR_R
					elif m == right:
						q.x = r.end.x + CHAR_R
					elif m == top:
						q.y = r.position.y - CHAR_R
					else:
						q.y = r.end.y + CHAR_R
				else:
					q += d / dist * (CHAR_R - dist)
	q.x = clampf(q.x, CHAR_R, world.x - CHAR_R)
	q.y = clampf(q.y, CHAR_R, world.y - CHAR_R)
	return q


static func is_free(p: Vector2) -> bool:
	ensure()
	if blocks_move(tile_at(p)):
		return false
	return resolve(p).distance_to(p) < 0.5


static func is_bush(p: Vector2) -> bool:
	return tile_at(p) == "%"


static func blocks_bullet(p: Vector2) -> bool:
	return blocks_bullet_tile(tile_at(p))


## 두 점 사이에 벽이 없나 (6px 간격으로 훑는다. 벽은 16px 칸이라 건너뛰지 않는다)
static func has_los(a: Vector2, b: Vector2) -> bool:
	var d := b - a
	var n := ceili(d.length() / 6.0)
	for i in range(1, n):
		if blocks_sight(tile_at(a + d * (float(i) / float(n)))):
			return false
	return true


## viewer가 target을 볼 수 있나: 시야 원 안 + 벽에 안 가림 + 수풀이면 가까울 때만
static func sees(viewer: Vector2, target: Vector2, radius: float = VISION_R) -> bool:
	var dist := viewer.distance_to(target)
	if dist > radius:
		return false
	if is_bush(target) and dist > BUSH_R:
		return false
	return has_los(viewer + Vector2(0, -6), target + Vector2(0, -6))


static func random_free_point(rng: RandomNumberGenerator) -> Vector2:
	ensure()
	for _i in 200:
		var t: Vector2i = _walk_tiles[rng.randi_range(0, _walk_tiles.size() - 1)]
		var p := Vector2(t.x * TILE + rng.randf_range(4, TILE - 4), t.y * TILE + rng.randf_range(4, TILE - 4))
		if is_free(p):
			return p
	return center


static func random_point_near(rng: RandomNumberGenerator, from: Vector2, rmin: float, rmax: float) -> Vector2:
	for _i in 30:
		var a := rng.randf() * TAU
		var p := from + Vector2(cos(a), sin(a)) * rng.randf_range(rmin, rmax)
		if is_free(p) and has_los(from, p):
			return p
	for _i in 30:
		var a := rng.randf() * TAU
		var p := from + Vector2(cos(a), sin(a)) * rng.randf_range(rmin * 0.5, rmax)
		if is_free(p):
			return p
	return random_free_point(rng)


static func _tile_point(t: Vector2i, rng: RandomNumberGenerator) -> Vector2:
	return Vector2(t.x * TILE + rng.randf_range(4, TILE - 4), t.y * TILE + rng.randf_range(4, TILE - 4))


## 명소 근처 아무 곳
static func random_hot_point(rng: RandomNumberGenerator) -> Vector2:
	ensure()
	if _hot_tiles.is_empty():
		return random_free_point(rng)
	for _i in 20:
		var p := _tile_point(_hot_tiles[rng.randi_range(0, _hot_tiles.size() - 1)], rng)
		if is_free(p):
			return p
	return random_free_point(rng)


## from 근처 수풀 (없으면 아무 곳)
static func random_bush_near(rng: RandomNumberGenerator, from: Vector2, rmax: float) -> Vector2:
	ensure()
	for _i in 20:
		if _bush_tiles.is_empty():
			break
		var t: Vector2i = _bush_tiles[rng.randi_range(0, _bush_tiles.size() - 1)]
		var p := _tile_point(t, rng)
		if p.distance_to(from) <= rmax and is_free(p):
			return p
	return random_point_near(rng, from, 40.0, rmax)


## 가로등 불빛 안인가
static func near_lamp(p: Vector2, r: float) -> bool:
	for l: Array in lights():
		if p.distance_to(l[0]) < r:
			return true
	return false


## 격자 길찾기: from에서 to까지 경유점(타일 중심) 목록. 첫 점은 생략한다
static func find_path(from: Vector2, to: Vector2) -> Array[Vector2]:
	ensure()
	if _astar == null:
		_astar = AStarGrid2D.new()
		_astar.region = Rect2i(0, 0, cols, rows)
		_astar.cell_size = Vector2(TILE, TILE)
		_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		_astar.update()
		for y in rows:
			for x in cols:
				if blocks_move(grid[y][x]):
					_astar.set_point_solid(Vector2i(x, y), true)
	var a := Vector2i(clampi(floori(from.x / TILE), 0, cols - 1), clampi(floori(from.y / TILE), 0, rows - 1))
	var b := Vector2i(clampi(floori(to.x / TILE), 0, cols - 1), clampi(floori(to.y / TILE), 0, rows - 1))
	var out: Array[Vector2] = []
	if _astar.is_point_solid(a) or _astar.is_point_solid(b):
		return out
	var ids := _astar.get_id_path(a, b)
	for i in range(1, ids.size()):
		out.append(Vector2(ids[i].x * TILE + TILE * 0.5, ids[i].y * TILE + TILE * 0.5))
	if not out.is_empty():
		out[out.size() - 1] = to
	return out
