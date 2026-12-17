extends SceneTree
## v3 규칙 점검: 맵 로딩, 벽 시야 가림, 수풀, 스태미나·탈진, 총(보이는 사람만), NPC 정상, 흥 전염, 길찾기.
## 실행: godot --headless --script test/vision_contagion_test.gd

var fails := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		fails += 1


func _initialize() -> void:
	call_deferred("_run")


func _wall_pair() -> Array:
	# 벽 한 칸을 사이에 둔 두 걷는 칸
	for y in range(2, MapData.rows - 2):
		for x in range(2, MapData.cols - 3):
			if MapData.tile(x, y) == "#" and MapData.WALK.contains(MapData.tile(x - 1, y)) and MapData.WALK.contains(MapData.tile(x + 1, y)):
				var a := Vector2((x - 1) * 16 + 8, y * 16 + 8)
				var b := Vector2((x + 1) * 16 + 8, y * 16 + 8)
				if MapData.is_free(a) and MapData.is_free(b):
					return [a, b]
	return []


func _open_line(rng: RandomNumberGenerator) -> Vector2:
	# 오른쪽으로 90px이 막힘없이 걷는 칸인 곳 (수풀·소품 없음)
	for _t in 3000:
		var p := MapData.random_free_point(rng)
		var ok := true
		for d in range(0, 96, 4):
			var q := p + Vector2(d, 0)
			if not MapData.is_free(q) or MapData.is_bush(q) or MapData.blocks_bullet(q + Vector2(0, -4)) or MapData.blocks_bullet(q + Vector2(0, -6)):
				ok = false
				break
		if ok:
			return p
	return Vector2.ZERO


func _run() -> void:
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	# 맵 5종 모두 읽히고, 길찾기로 어디든 갈 수 있다
	var names := {}
	for s in range(1, 60):
		MapData.set_seed(s)
		names[MapData.map_name] = true
	check(names.size() >= 5, "맵 5종 로딩: %s" % ", ".join(PackedStringArray(names.keys())))
	for f in MapData.MAP_FILES:
		MapData.forced_map = f
		MapData.set_seed(7)
		var rng := RandomNumberGenerator.new()
		rng.seed = 3
		var ok := 0
		for i in 20:
			var a := MapData.random_free_point(rng)
			var b := MapData.random_free_point(rng)
			if not MapData.find_path(a, b).is_empty() or a.distance_to(b) < 16:
				ok += 1
		check(ok == 20, "%s: 무작위 두 지점 길찾기 %d/20" % [MapData.map_name, ok])
		var pair := _wall_pair()
		if not pair.is_empty():
			check(not MapData.has_los(pair[0], pair[1]), "%s: 벽 너머는 안 보임" % MapData.map_name)
	MapData.forced_map = "gyeongbokgung"

	var net = root.get_node("Net")
	net.start_solo("테스터", "hider")
	var gs = net.server
	gs.phase = 2
	var ents: Array = gs.ents.values()
	var me = null
	var origin = null
	var npcs: Array = []
	var seeker = null
	for e in ents:
		if e.peer == 1:
			me = e
		elif e.kind == 1 and origin == null:
			origin = e
		elif e.kind == 0:
			npcs.append(e)
		elif e.kind == 2:
			seeker = e
	check(npcs.size() == 40, "NPC 40명")
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 11
	# 시야: 벽 너머는 못 본다
	var pair2 := _wall_pair()
	seeker.pos = pair2[0]
	me.pos = pair2[1]
	check(not gs.can_see(seeker, me), "술래는 벽 너머 도망자를 못 봄")
	# 수풀: 가만히 있으면 40px 밖에서 안 보이고, 흥은 수풀이 못 가린다
	var bush := Vector2.ZERO
	for _t in 2000:
		var p := MapData.random_bush_near(rng2, MapData.center, 2000.0)
		if MapData.is_bush(p):
			bush = p
			break
	me.pos = bush
	me.emote = 0
	var far := Vector2.ZERO
	for a in 16:
		var q: Vector2 = bush + Vector2.from_angle(TAU * a / 16.0) * 70.0
		if MapData.is_free(q) and MapData.has_los(q + Vector2(0, -6), bush + Vector2(0, -6)):
			far = q
			break
	if far != Vector2.ZERO:
		seeker.pos = far
		check(not gs.can_see(seeker, me), "수풀 속 가만히 = 70px 밖 술래에게 안 보임")
		me.emote = Emotes.DANCE
		check(gs.can_see(seeker, me), "수풀 속이라도 흥은 보임")
		me.emote = 0
	# 스태미나: 계속 달리면 탈진하고 느려진다
	me.pos = MapData.random_free_point(rng2)
	me.stamina = 100.0
	me.exhaust = 0.0
	me.running = false
	me.run_input = true
	var t := 0.0
	while me.exhaust <= 0.0 and t < 10.0:
		gs._speed(me, 1.0 / 60.0, true)
		t += 1.0 / 60.0
	check(t > 3.0 and t < 4.2, "도망자 전력 질주 %.1f초 뒤 탈진 (기획 3.6초)" % t)
	check(is_equal_approx(gs._speed(me, 1.0 / 60.0, true), gs.EXHAUST_SPEED_HIDER), "탈진 중 속도 24")
	me.run_input = false
	# 흥 전염: 유저만, NPC는 안 따라 함
	for e in ents:
		e.emote = 0
		e.pending_emote = 0
		e.stun = 0.0
		e.wait = 5.0
	var spot := _open_line(rng2)
	origin.pos = spot
	me.pos = spot + Vector2(18, 0)
	me.gauge = 70.0
	for k in 3:
		npcs[k].pos = spot + Vector2(-10 - k * 6, 0)
	seeker.pos = Vector2(-500, -500)
	gs._start_emote(origin, Emotes.DANCE)
	for i in 60:
		for e in ents:
			if e.alive:
				gs._step(e, 1.0 / 60.0)
	var npc_d := 0
	for k in 3:
		if npcs[k].emote != 0:
			npc_d += 1
	check(npc_d == 0, "NPC는 따라 추지 않음")
	check(me.emote == Emotes.DANCE, "옆의 도망자는 따라 춤")
	# NPC 60초 이상행동 없음
	for e in ents:
		e.emote = 0
		e.wait = 0.0
	var npc_emotes := 0
	for i in 60 * 30:
		for e in npcs:
			gs._step(e, 1.0 / 60.0)
			if e.emote != 0:
				npc_emotes += 1
	check(npc_emotes == 0, "30초 동안 NPC 이상행동 0회")
	# 총: 보이는 NPC를 쏘면 기절, 안 보이는 사람은 안 맞는다
	var line := _open_line(rng2)
	for e in ents:
		if e != seeker:
			e.pos = Vector2(-900, -900) + Vector2(e.id * 3, 0)
		e.emote = 0
		e.stun = 0.0
	seeker.pos = line
	seeker.cooldown = 0.0
	npcs[0].pos = line + Vector2(60, 0)
	gs._seeker_shoot(seeker, Vector2.RIGHT)
	check(seeker.stun > 0.0 and is_equal_approx(seeker.stun, 2.0), "NPC 쏘면 술래 2초 기절")
	seeker.stun = 0.0
	seeker.emote = 0
	seeker.cooldown = 0.0
	npcs[0].pos = line + Vector2(62, 0)
	gs._seeker_shoot(seeker, Vector2.RIGHT)
	check(is_equal_approx(seeker.stun, 3.5), "12초 안에 또 헛방이면 3.5초 기절")
	seeker.stun = 0.0
	seeker.emote = 0
	seeker.cooldown = 0.0
	npcs[0].pos = Vector2(-900, 900)
	me.alive = true
	me.pos = line + Vector2(70, 0)
	gs._seeker_shoot(seeker, Vector2.RIGHT)
	check(not me.alive, "보이는 도망자를 쏘면 탈락")
	# 사거리(128) 밖은 안 맞는다
	origin.alive = true
	origin.pos = line + Vector2(140, 0)
	seeker.cooldown = 0.0
	if MapData.is_free(origin.pos):
		gs._seeker_shoot(seeker, Vector2.RIGHT)
		check(origin.alive, "사거리 128 밖 도망자는 안 맞음")
	print("DONE fails=", fails)
	quit(fails)
