extends Node
## QA 재현 프로브: docs/qa_report.md의 버그를 하나씩 재현한다. "BUG"는 문제가 재현됐다는 뜻, "OK"는 정상.
## 실행: timeout 200 godot --headless --script test/qa_probe.gd

var bugs := 0
var gs: GameServer
var events: Array = []
var snaps: Array = []


func report(is_bug: bool, label: String) -> void:
	print(("BUG  " if is_bug else "OK   ") + label)
	if is_bug:
		bugs += 1


func _ready() -> void:
	call_deferred("_run")


func _open_line(rng: RandomNumberGenerator, length: int) -> Vector2:
	for _t in 5000:
		var p := MapData.random_free_point(rng)
		var ok := true
		for d in range(-16, length, 4):
			for dy in [-14, -6, 0, 6]:
				var q := p + Vector2(d, dy)
				if not MapData.is_free(q) or MapData.is_bush(q) or MapData.blocks_bullet(q + Vector2(0, -4)) or MapData.near_lamp(q, 60.0):
					ok = false
					break
			if not ok:
				break
		if ok:
			return p
	return Vector2.ZERO


func _park_all() -> void:
	for e: GameServer.Ent in gs.ents.values():
		e.pos = Vector2(-2000, -2000) + Vector2(e.id * 3, 0)
		e.emote = 0
		e.stun = 0.0
		e.wait = 99.0
		e.path.clear()
		e.cooldown = 0.0


func _run() -> void:
	var net: Node = get_tree().root.get_node_or_null("Net")
	if net == null:
		var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
		get_tree().root.add_child(main)
		net = get_tree().root.get_node("Net")
	net.event_received.connect(func(ev: Dictionary) -> void: events.append(ev))
	net.snapshot_received.connect(func(d: PackedInt32Array, m: Dictionary) -> void: snaps.append([d, m]))
	MapData.forced_map = "hongdae"
	gs = GameServer.new()
	get_tree().root.add_child(gs)
	gs.set_physics_process(false)
	gs.rng.seed = 42
	gs.setup_solo("QA", "seeker")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5

	var sk := gs._seeker()
	var hiders: Array = []
	var npcs: Array = []
	for e: GameServer.Ent in gs.ents.values():
		if e.kind == GameServer.Kind.HIDER:
			hiders.append(e)
		elif e.kind == GameServer.Kind.NPC:
			npcs.append(e)

	# 1) 엔티티 id 순서로 도망자를 알아낼 수 있다 (술래 1, 도망자 2..H+1, NPC 그 뒤)
	var ids: Array = []
	for h: GameServer.Ent in hiders:
		ids.append(h.id)
	ids.sort()
	var contiguous: bool = ids[0] == sk.id + 1 and ids[-1] == sk.id + hiders.size()
	var npc_min := 99999
	for n: GameServer.Ent in npcs:
		npc_min = mini(npc_min, n.id)
	report(contiguous and npc_min > ids[-1], "id 순서 누설: 술래=%d, 도망자=%s, NPC 최소 id=%d (스냅숏 id만 보고 도망자 판별 가능)" % [sk.id, str(ids), npc_min])

	# 2) 숨기 단계 동안 술래에게 가는 스냅숏에 근처 사람이 담긴다 (화면만 가리고 데이터는 보냄)
	gs.phase = GameServer.Phase.HIDING
	_park_all()
	var line := _open_line(rng, 120)
	sk.pos = line
	(hiders[0] as GameServer.Ent).pos = line + Vector2(60, 0)
	snaps.clear()
	gs._send_snapshots()
	var leaked := false
	if not snaps.is_empty():
		var d: PackedInt32Array = snaps[-1][0]
		for i in range(0, d.size(), 4):
			if d[i] == (hiders[0] as GameServer.Ent).id:
				leaked = true
	report(leaked, "숨기 단계 술래 스냅숏에 60px 앞 도망자 포함 (클라 암전만으로 가림)")

	# 3) 숨기 단계에도 달리면 스태미나가 준다 (기획: 숨기 시간 달리기 무료)
	var h0: GameServer.Ent = hiders[0]
	h0.stamina = 100.0
	h0.exhaust = 0.0
	h0.running = false
	h0.run_input = true
	for _i in 60:
		gs._speed(h0, 1.0 / 60.0, true)
	report(h0.stamina < 99.0, "숨기 단계 1초 달리기 뒤 스태미나 %.1f (기획: 100 유지)" % h0.stamina)
	h0.run_input = false

	# 4) 화면 탭 조준 오프셋: 몸통(발 위 11px)을 탭하면 가로 사격이 빗나간다
	gs.phase = GameServer.Phase.PLAYING
	_park_all()
	sk.pos = line
	sk.stun = 0.0
	sk.cooldown = 0.0
	var npc0: GameServer.Ent = npcs[0]
	npc0.pos = line + Vector2(90, 0)
	gs._seeker_shoot(sk, Vector2(90, -11) - GameServer.BODY) # 클라이언트 _tap_world가 보내는 값: 탭 위치(몸통) - 내 몸 높이
	report(sk.stun <= 0.0, "90px 옆 NPC의 몸통(발 위 11px)을 탭해서 쏘면 빗나감 (stun=%.1f)" % sk.stun)
	sk.stun = 0.0
	sk.emote = 0
	sk.cooldown = 0.0
	npc0.pos = Vector2(-3000, 0)
	h0.alive = true
	h0.pos = line + Vector2(90, 0)
	gs._seeker_shoot(sk, Vector2(90, -16) - GameServer.BODY)
	report(h0.alive, "90px 옆 도망자 머리 쪽(발 위 16px)을 탭하면 안 맞음")
	h0.alive = true

	# 5) 흥 음악 이벤트가 거리와 상관없이 모두에게 정확한 좌표와 id로 간다
	_park_all()
	sk.pos = line
	h0.pos = MapData.random_free_point(rng)
	for _t in 200:
		if h0.pos.distance_to(sk.pos) > 500.0:
			break
		h0.pos = MapData.random_free_point(rng)
	events.clear()
	gs._start_emote(h0, Emotes.DANCE)
	var got := false
	for ev: Dictionary in events:
		if ev.get("type") == "music" and int(ev.get("id", 0)) == h0.id:
			got = true
	report(got, "%.0fpx 밖(소리 반경 300 밖) 흥 폭발이 술래에게 정확한 x,y,id로 전송됨" % h0.pos.distance_to(sk.pos))
	h0.emote = 0

	# 6) 발소리: 기획은 0.5초마다 ±20px 흔들린 자리, 구현은 스냅숏마다(15Hz) 정확한 자리
	_park_all()
	var pair := _wall_pair()
	if not pair.is_empty():
		sk.pos = pair[0]
		h0.pos = pair[1]
		h0.running = true
		h0.moving = true
		snaps.clear()
		for _i in 15:
			gs._send_snapshots()
		var n := 0
		var exact := 0
		for s: Array in snaps:
			for m: Array in (s[1] as Dictionary).get("marks", []):
				if int(m[2]) == 0:
					n += 1
					if Vector2(float(m[0]), float(m[1])).distance_to(h0.pos) < 0.5:
						exact += 1
		report(n > 2 or exact > 0, "벽 너머 달리는 도망자: 1초에 발소리 %d개, 그중 정확한 위치 %d개 (기획: 0.5초마다 ±20px)" % [n, exact])
		h0.running = false

	# 7) 봇 술래: 의심 대상이 안 보여도 '실제 현재 위치'로 길찾기 (벽 투시)
	if not pair.is_empty():
		_park_all()
		sk.pos = pair[0]
		h0.pos = pair[1]
		sk.suspicion.clear()
		sk.suspicion[h0.id] = 5.0
		sk.path.clear()
		sk.wait = 0.0
		var far := MapData.random_free_point(rng)
		for _t in 200:
			if far.distance_to(sk.pos) > 250.0:
				break
			far = MapData.random_free_point(rng)
		h0.pos = far # 본 적 없는 곳으로 순간이동
		gs._bot_seeker(sk, 1.0 / 60.0)
		var ends_at_true: bool = not sk.path.is_empty() and sk.path[-1].distance_to(far) < 1.0
		report(ends_at_true, "봇 술래가 안 보이는 의심 대상의 실제 현재 위치(%s)로 길찾기" % far)
		sk.suspicion.clear()
		sk.path.clear()

	# 8) 봇 술래 소리 추적: 추측 지점이 두꺼운 벽 안이면 길찾기 실패
	var fail := 0
	var total := 0
	for f in MapData.MAP_FILES:
		MapData.forced_map = f
		MapData.set_seed(77)
		var r2 := RandomNumberGenerator.new()
		r2.seed = 9
		var ff := 0
		for _i in 400:
			var a := MapData.random_free_point(r2)
			var b := MapData.random_free_point(r2)
			var guess := MapData.random_point_near(r2, b, 0.0, 60.0) # 서버와 같은 방식
			if MapData.find_path(a, guess).is_empty() and a.distance_to(guess) > 16.0:
				ff += 1
		print("     %s: 소리 추측 지점 길찾기 실패 %d/400" % [MapData.map_name, ff])
		fail += ff
		total += 400
	report(fail > total / 50, "봇 술래 소리 추적 길찾기 실패율 %.1f%%" % (100.0 * fail / total))

	# 9) 맵 연결성 (반전 포함): 모든 걷는 칸이 한 덩어리인가
	for f in MapData.MAP_FILES:
		MapData.forced_map = f
		for s in [1, 2, 3, 4]:
			MapData.set_seed(s)
			var comps := _components()
			if comps > 1:
				report(true, "%s(seed %d): 걷는 칸이 %d덩어리로 끊김" % [MapData.map_name, s, comps])
				break
	MapData.forced_map = ""

	# 10) 통금 시야 144 > 사거리 128: 보이는데 못 맞히는 띠
	# 통금: 시야 144 안 130px 앞 보이는 도망자를 쏘면 맞아야 한다
	gs.final_sent = true
	_park_all()
	sk.pos = line
	sk.stun = 0.0
	sk.cooldown = 0.0
	h0.alive = true
	h0.pos = line + Vector2(130, 0)
	var vis: bool = gs.can_see(sk, h0) and MapData.is_free(h0.pos)
	if vis:
		gs._seeker_shoot(sk, h0.pos - sk.pos)
		report(h0.alive, "통금 시야 144 안 130px 도망자를 못 맞힘")
	gs.final_sent = false

	print("PROBE DONE bugs=", bugs)
	get_tree().quit(0)


func _wall_pair() -> Array:
	for y in range(2, MapData.rows - 2):
		for x in range(2, MapData.cols - 3):
			if MapData.tile(x, y) == "#" and MapData.WALK.contains(MapData.tile(x - 1, y)) and MapData.WALK.contains(MapData.tile(x + 1, y)):
				var a := Vector2((x - 1) * 16 + 8, y * 16 + 8)
				var b := Vector2((x + 1) * 16 + 8, y * 16 + 8)
				if MapData.is_free(a) and MapData.is_free(b) and not MapData.is_bush(b):
					return [a, b]
	return []


func _components() -> int:
	var seen := {}
	var comps := 0
	for y in MapData.rows:
		for x in MapData.cols:
			var k := Vector2i(x, y)
			if seen.has(k) or MapData.blocks_move(MapData.tile(x, y)):
				continue
			comps += 1
			var stack: Array[Vector2i] = [k]
			seen[k] = true
			while not stack.is_empty():
				var c: Vector2i = stack.pop_back()
				for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var n := c + d
					if seen.has(n) or MapData.blocks_move(MapData.tile(n.x, n.y)):
						continue
					seen[n] = true
					stack.append(n)
	return comps
