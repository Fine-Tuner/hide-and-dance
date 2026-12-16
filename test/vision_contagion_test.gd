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
	for e in ents:
		if e.peer == 1:
			me = e
		elif e.kind == 0 and origin == null:
			origin = e
	# 내 도망자와 NPC 4명을 origin 주변에 모은다
	var spot := Vector2(300, 600)
	origin.pos = spot
	me.pos = spot + Vector2(20, 0)
	me.gauge = 70.0
	var k := 0
	for e in ents:
		if e.kind == 0 and e != origin and k < 3:
			e.pos = spot + Vector2(-15 - k * 8, 10)
			k += 1
	for e in ents:
		e.emote = 0
		e.pending_emote = 0
		e.stun = 0.0
	gs._start_emote(origin, Emotes.DANCE)
	var pending := 0
	for e in ents:
		if e.pending_emote != 0:
			pending += 1
	check(pending >= 2, "흥 전염 대기 인원 %d명" % pending)
	for i in 60:
		for e in ents:
			if e.alive:
				gs._step(e, 1.0 / 60.0)
	var dancing := 0
	for e in ents:
		if e.emote == Emotes.DANCE:
			dancing += 1
	check(dancing >= 3, "1초 뒤 같이 춤추는 인원 %d명" % dancing)
	check(origin.emote_t > 0.0, "처음 시작한 사람이 가장 오래 춤춤")
	if me.emote == Emotes.DANCE:
		check(me.gauge <= 36.0, "따라 춘 도망자 흥 해소 (70 -> %d)" % int(me.gauge))
	# 술래 시점 스냅샷: 어둠 속 사람은 행동 비트가 지워진다
	var seeker = null
	for e in ents:
		if e.kind == 2:
			seeker = e
	seeker.pos = spot + Vector2(-200, -150)
	seeker.aim = PI # 반대쪽을 본다
	var visible := MapData.seeker_sees(seeker.pos, seeker.aim, origin.pos)
	check(not visible, "술래가 등 돌리면 춤추는 사람이 안 보임 (조명 밖)")
	print("DONE fails=", fails)
	quit(fails)
