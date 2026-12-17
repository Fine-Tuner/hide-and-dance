extends SceneTree
## 손전등 시야와 흥 전염 단위 점검. 실행: godot --headless --script test/vision_contagion_test.gd

var fails := 0

func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		fails += 1

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	# 시야: 정면은 보이고, 뒤쪽 어둠은 안 보이고, 발밑과 가로등 아래는 보인다
	var s := Vector2(300, 600)
	check(MapData.seeker_sees(s, 0.0, s + Vector2(120, 0)), "손전등 정면 120px 보임")
	check(not MapData.seeker_sees(s, 0.0, s + Vector2(-120, 0)) or MapData.is_lit(s + Vector2(-120, 0)), "등 뒤 120px 안 보임(조명 아니면)")
	check(MapData.seeker_sees(s, PI, s + Vector2(20, 0)), "발밑 20px은 항상 보임")
	var lamp: Vector2 = MapData.lights()[0][0]
	check(MapData.seeker_sees(lamp + Vector2(600, 0), 0.0, lamp + Vector2(5, 5)), "가로등 아래는 멀리서도 보임")
	print("조명 수: ", MapData.lights().size())

	# 전염
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var net = root.get_node("Net")
	net.start_solo("테스터", "hider")
	var gs = net.server
	gs.phase = 2
	var ents: Array = gs.ents.values()
	var origin = null
	var me = null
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
	# 술래는 멀리 치워 둔다
	seeker.pos = Vector2(1270, 790)
	seeker.aim = 0.0
	var spot := MapData.random_free_point(RandomNumberGenerator.new())
	origin.pos = spot
	me.pos = MapData.resolve(spot + Vector2(18, 0))
	me.gauge = 70.0
	for k in 3:
		npcs[k].pos = MapData.resolve(spot + Vector2(-14 - k * 8, 10))
	for e in ents:
		e.emote = 0
		e.pending_emote = 0
		e.stun = 0.0
		e.wait = 5.0
	gs._start_emote(origin, Emotes.DANCE)
	for i in 60:
		for e in ents:
			if e.alive:
				gs._step(e, 1.0 / 60.0)
	var npc_dancing := 0
	for k in 3:
		if npcs[k].emote != 0:
			npc_dancing += 1
	check(npc_dancing == 0, "NPC는 따라 추지 않음 (%d명)" % npc_dancing)
	check(me.emote == Emotes.DANCE, "옆의 유저 도망자는 따라 춤")
	check(me.gauge <= 36.0, "따라 춘 도망자 흥 해소 (70 -> %d)" % int(me.gauge))
	# NPC가 혼자 이상한 행동을 하는지: 60초 동안 지켜본다
	for e in ents:
		e.emote = 0
		e.wait = 0.0
	var npc_emotes := 0
	for i in 60 * 60:
		for e in ents:
			if e.alive and e.kind != 2:
				gs._step(e, 1.0 / 60.0)
		for e in npcs:
			if e.emote != 0:
				npc_emotes += 1
	check(npc_emotes == 0, "60초 동안 NPC 이상행동 0회")
	# 총: 정면 NPC를 쏘면 술래 기절, 도망자를 쏘면 탈락
	var clear := Vector2.ZERO
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for t in 500:
		var p := MapData.random_free_point(rng)
		var ok := true
		for d in range(0, 80, 3):
			if MapData.blocks_bullet(p + Vector2(d, -4)) or not MapData.is_free(p + Vector2(d, 0)):
				ok = false
				break
		if ok:
			clear = p
			break
	for e in ents:
		if e != seeker:
			e.pos = Vector2(5, 5) + Vector2(e.id * 3, 0)
		e.stun = 0.0
		e.emote = 0
	seeker.pos = clear
	seeker.cooldown = 0.0
	npcs[0].pos = clear + Vector2(60, 3)
	gs._seeker_shoot(seeker, Vector2.RIGHT)
	check(seeker.stun > 0.0, "NPC 쏘면 술래 기절")
	check(npcs[0].emote == 0 and npcs[0].alive, "맞은 NPC는 멀쩡함")
	seeker.stun = 0.0
	seeker.emote = 0
	seeker.cooldown = 0.0
	npcs[0].pos = Vector2(5, 700)
	me.pos = clear + Vector2(70, -4)
	gs._seeker_shoot(seeker, Vector2.RIGHT)
	check(not me.alive, "도망자 쏘면 탈락")
	check(seeker.stun <= 0.0, "도망자 맞히면 기절 안 함")
	# 엄폐: 나무 기둥 뒤는 안 맞는다
	var tree = null
	for o in MapData.obstacles():
		if o["kind"] == MapData.Kind.TREE:
			tree = o
			break
	var tp: Vector2 = tree["pos"]
	origin.alive = true
	origin.pos = tp + Vector2(20, 0)
	seeker.pos = tp + Vector2(-40, 0)
	seeker.cooldown = 0.0
	seeker.stun = 0.0
	gs._seeker_shoot(seeker, Vector2.RIGHT)
	check(origin.alive, "나무 기둥 뒤 도망자는 총알이 막힘")
	# 랜덤 맵: 시드가 다르면 맵이 다르다
	MapData.set_seed(11)
	var a := MapData.obstacles().size()
	var ca := MapData.center
	MapData.set_seed(22)
	var b := MapData.obstacles().size()
	var cb := MapData.center
	check(ca != cb or a != b, "시드마다 다른 맵 (%d개 %s / %d개 %s)" % [a, ca, b, cb])
	MapData.set_seed(11)
	check(MapData.obstacles().size() == a and MapData.center == ca, "같은 시드면 같은 맵")
	print("DONE fails=", fails)
	quit(fails)
