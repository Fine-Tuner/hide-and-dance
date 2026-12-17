extends Node
## 밸런스 시뮬레이션: 5개 맵에서 AI끼리(봇 술래 1 vs 봇 도망자 3, NPC 40) 라운드를 돌려 통계를 낸다.
## GameServer를 직접 만들고 _physics_process(1/60)를 손으로 돌린다(화면 없음, 실제 시간보다 훨씬 빠름).
## 실행: timeout 590 godot --headless --script test/balance_sim.gd -- [라운드수=4] [맵 이름...]
##   예) ... -- 6 hongdae namsan
## 출력: 라운드별 한 줄 + 맵별 표(마크다운) + 성능(µs)

const DT := 1.0 / 60.0
const STUCK_T := 20.0 ## 대기 중이 아닌데 4px 안에서 이만큼 머물면 '멈춤'
const DENSITY_EVERY := 10.0 ## 술래 시야 안 인원을 재는 간격(초)

var gs: GameServer
var r := {} ## 이번 라운드 통계
var pre := {} ## 스텝 직전 상태 id -> {alive, emote, gauge, path, wait}
var chase: Array = [] ## 들린 폭발 추적: [id]
var sound_check := false


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var rounds := 4
	var maps: Array[String] = []
	for a in args:
		if a.is_valid_int():
			rounds = int(a)
		elif MapData.MAP_FILES.has(a):
			maps.append(a)
	if maps.is_empty():
		maps = MapData.MAP_FILES.duplicate()
	var net: Node = get_tree().root.get_node_or_null("Net")
	if net == null:
		var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
		get_tree().root.add_child(main)
		net = get_tree().root.get_node("Net")
	net.event_received.connect(_on_event)
	gs = GameServer.new()
	get_tree().root.add_child(gs)
	gs.set_physics_process(false) # 직접 돌린다

	var table: Array = []
	var seed_base := 1000
	for m in maps:
		MapData.forced_map = m
		var agg := {"map": m, "rounds": 0, "seeker_win": 0, "catches": 0, "miss": 0, "shots": 0, "shots_hider": 0,
			"first_catch": [], "burst_seen": 0, "burst_unseen": 0, "burst_heard": 0, "burst_full": 0, "burst_early": 0,
			"chase_ok": 0, "chase_n": 0, "first_cue": [], "stuck": 0, "inside": 0, "overlap": 0, "abort": 0,
			"density": [], "caught_dancing": 0, "caught_still": 0, "seen_frac": [], "bush_frac": [],
			"danger_frac": [], "seeker_still": [], "sound_fail": 0, "sound_n": 0, "step_us": [], "stun_t": 0.0,
			"end_t": [], "name": ""}
		for i in rounds:
			gs.rng.seed = seed_base + i * 7919
			_play_round()
			agg["name"] = MapData.map_name
			agg["rounds"] += 1
			if r["winner"] == "seeker":
				agg["seeker_win"] += 1
			for k in ["catches", "miss", "shots", "shots_hider", "burst_seen", "burst_unseen", "burst_heard", "burst_full",
					"burst_early", "chase_ok", "chase_n", "stuck", "inside", "overlap", "abort", "caught_dancing",
					"caught_still", "sound_fail", "sound_n"]:
				agg[k] += r[k]
			agg["stun_t"] += r["stun_t"]
			if r["first_catch"] >= 0.0:
				agg["first_catch"].append(r["first_catch"])
			if r["first_cue"] >= 0.0:
				agg["first_cue"].append(r["first_cue"])
			agg["density"].append_array(r["density"])
			agg["seen_frac"].append(r["seen_frac"])
			agg["bush_frac"].append(r["bush_frac"])
			agg["danger_frac"].append(r["danger_frac"])
			agg["seeker_still"].append(r["seeker_still"])
			agg["step_us"].append(r["step_us"])
			agg["end_t"].append(r["end_t"])
			print("[round] %s #%d mirror=%s winner=%s catches=%d shots=%d miss=%d bursts(seen/unseen)=%d/%d first_catch=%.1f first_cue=%.1f stuck=%d inside=%d end=%.0f step=%.0fus" % [
				m, i + 1, str(MapData.grid.size() > 0 and r["mirror"]), r["winner"], r["catches"], r["shots"], r["miss"],
				r["burst_seen"], r["burst_unseen"], r["first_catch"], r["first_cue"], r["stuck"], r["inside"], r["end_t"], r["step_us"]])
			for ex: String in r["examples"]:
				print("    ", ex)
		agg["perf"] = _bench_snapshots()
		table.append(agg)
	_print_table(table)
	MapData.forced_map = ""
	get_tree().quit(0)


func _avg(a: Array) -> float:
	if a.is_empty():
		return -1.0
	var s := 0.0
	for v in a:
		s += float(v)
	return s / a.size()


func _print_table(table: Array) -> void:
	print("")
	print("| 맵 | 판 | 술래 승률 | 평균 잡음(/3) | NPC 헛방 | 발사(명중) | 첫 잡기 평균(초) | 잡힌 때 춤/평소 | 폭발 보임/안보임 | 폭발 100%%/봇선제 | 들린 폭발 | 소리 추적 성공 | 소리 길찾기 실패 | 첫 음표(초) | 기절 합(초) | 시야 내 인원 | 도망자 노출률 | 수풀 체류 | 박동 시간 | 술래 정지율 | NPC 멈춤 | 경로 포기/분 | 벽 안 | 벽 겹침 | 스텝 µs | 스냅숏 8명 µs | can_see µs |")
	print("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
	for a: Dictionary in table:
		var n: int = a["rounds"]
		var perf: Dictionary = a["perf"]
		print("| %s | %d | %d%% | %.2f | %d (%.1f/판) | %d (%d) | %s (%d판 무득점) | %d/%d | %d/%d | %d/%d | %d | %d/%d | %d/%d | %s | %.0f | %.1f | %.1f%% | %.0f%% | %.0f%% | %.0f%% | %d | %.1f | %d | %d | %.0f | %.0f | %.1f |" % [
			a["name"], n, int(100.0 * a["seeker_win"] / maxf(1, n)), float(a["catches"]) / maxf(1, n),
			a["miss"], float(a["miss"]) / maxf(1, n), a["shots"], a["shots_hider"],
			("%.1f" % _avg(a["first_catch"])) if not a["first_catch"].is_empty() else "-", n - a["first_catch"].size(),
			a["caught_dancing"], a["caught_still"], a["burst_seen"], a["burst_unseen"], a["burst_full"], a["burst_early"],
			a["burst_heard"], a["chase_ok"], a["chase_n"], a["sound_fail"], a["sound_n"],
			("%.1f" % _avg(a["first_cue"])) if not a["first_cue"].is_empty() else "-", a["stun_t"],
			_avg(a["density"]), 100.0 * _avg(a["seen_frac"]), 100.0 * _avg(a["bush_frac"]), 100.0 * _avg(a["danger_frac"]),
			100.0 * _avg(a["seeker_still"]), a["stuck"], float(a["abort"]) / maxf(1.0, n * 160.0 / 60.0) / 40.0,
			a["inside"], a["overlap"], _avg(a["step_us"]), perf["snap_us"], perf["cansee_us"]])
	var tot := {"n": 0, "w": 0, "c": 0}
	for a: Dictionary in table:
		tot["n"] += a["rounds"]
		tot["w"] += a["seeker_win"]
		tot["c"] += a["catches"]
	print("")
	print("TOTAL rounds=%d seeker_win=%d%% avg_catches=%.2f" % [tot["n"], int(100.0 * tot["w"] / maxf(1, tot["n"])), float(tot["c"]) / maxf(1, tot["n"])])


func _new_stats() -> Dictionary:
	return {"winner": "", "catches": 0, "miss": 0, "shots": 0, "shots_hider": 0, "first_catch": -1.0, "first_cue": -1.0,
		"burst_seen": 0, "burst_unseen": 0, "burst_heard": 0, "burst_full": 0, "burst_early": 0, "chase_ok": 0, "chase_n": 0,
		"stuck": 0, "inside": 0, "overlap": 0, "abort": 0, "density": [], "caught_dancing": 0, "caught_still": 0,
		"seen_frac": 0.0, "bush_frac": 0.0, "danger_frac": 0.0, "seeker_still": 0.0, "examples": [], "sound_fail": 0,
		"sound_n": 0, "step_us": 0.0, "stun_t": 0.0, "end_t": 0.0, "mirror": false}


func _elapsed() -> float:
	return GameServer.ROUND_TIME - gs.time_left


func _play_round() -> void:
	r = _new_stats()
	chase.clear()
	if gs.players.is_empty():
		gs.setup_solo("QA", "hider")
	else:
		gs.start_round()
	# 사람 도망자를 봇으로 바꾼다 → 봇 술래 1 vs 봇 도망자 3. 플레이어 1은 관전자(술래 시점)로 남아 스냅숏 비용도 잰다.
	for e: GameServer.Ent in gs.ents.values():
		if e.peer == 1:
			e.peer = 0
			e.bot = true
			e.name = "AI 도망자(QA)"
	# 반전 여부: 첫 줄이 원본 파일 첫 줄과 다르면 반전
	var src := FileAccess.get_file_as_string("res://maps/%s.txt" % MapData.forced_map)
	for line in src.split("\n"):
		if not line.begins_with("@") and line.strip_edges() != "":
			var w := MapData.cols
			r["mirror"] = MapData.grid[0] != line.strip_edges(false, true).rpad(w, "#")
			break
	var anchor := {}
	var dens_next := DENSITY_EVERY
	var play_t := 0.0
	var seen_t := 0.0
	var bush_t := 0.0
	var danger_t := 0.0
	var hider_t := 0.0
	var still_t := 0.0
	var steps := 0
	var us_total := 0
	var guard := 0
	while gs.phase != GameServer.Phase.RESULT and guard < 60 * 200:
		guard += 1
		_snapshot_pre()
		var t0 := Time.get_ticks_usec()
		gs._physics_process(DT)
		us_total += Time.get_ticks_usec() - t0
		steps += 1
		var sk := gs._seeker()
		if sound_check:
			sound_check = false
			r["sound_n"] += 1
			if sk.path.is_empty():
				r["sound_fail"] += 1
		# 벽 안/겹침 검사
		for e: GameServer.Ent in gs.ents.values():
			if not e.alive:
				continue
			if MapData.blocks_move(MapData.tile_at(e.pos)):
				r["inside"] += 1
				if r["examples"].size() < 6:
					r["examples"].append("INSIDE kind=%d id=%d pos=%s tile=%s phase=%d emote=%d" % [e.kind, e.id, e.pos, MapData.tile_at(e.pos), gs.phase, e.emote])
			elif MapData.resolve(e.pos).distance_to(e.pos) > 1.0:
				r["overlap"] += 1
		if gs.phase != GameServer.Phase.PLAYING:
			continue
		play_t += DT
		# 잡힘: 직전에 춤추고 있었나
		for e: GameServer.Ent in gs.ents.values():
			if e.kind == GameServer.Kind.HIDER and pre.has(e.id) and pre[e.id]["alive"] and not e.alive:
				if int(pre[e.id]["emote"]) != 0:
					r["caught_dancing"] += 1
				else:
					r["caught_still"] += 1
		# 들린 폭발 추적: 춤 끝나기 전에 술래 시야에 들어오나
		var keep: Array = []
		for id: int in chase:
			var h: GameServer.Ent = gs.ents.get(id)
			if h == null or not h.alive:
				r["chase_ok"] += 1 # 춤추다 잡힘 = 추적 성공
				continue
			if h.emote == 0:
				continue
			if gs.can_see(sk, h):
				r["chase_ok"] += 1
				continue
			keep.append(id)
		chase = keep
		# 도망자 노출·수풀·박동
		for e: GameServer.Ent in gs.ents.values():
			if e.kind != GameServer.Kind.HIDER or not e.alive:
				continue
			hider_t += DT
			if gs.can_see(sk, e):
				seen_t += DT
			if MapData.is_bush(e.pos):
				bush_t += DT
			if e.pos.distance_to(sk.pos) <= GameServer.SOUND_R:
				danger_t += DT
		if not sk.moving:
			still_t += DT
		if sk.stun > 0.0:
			r["stun_t"] += DT
		# 시야 내 인원 (술래 기준, 나 제외)
		if _elapsed() >= dens_next:
			dens_next += DENSITY_EVERY
			var n := 0
			for e: GameServer.Ent in gs.ents.values():
				if e != sk and e.alive and gs.can_see(sk, e):
					n += 1
			r["density"].append(n)
		# NPC 멈춤·경로 포기
		for e: GameServer.Ent in gs.ents.values():
			if e.kind != GameServer.Kind.NPC:
				continue
			var p: Dictionary = pre.get(e.id, {})
			if not p.is_empty() and int(p["path"]) > 0 and e.path.is_empty() and e.wait > 0.0 and e.pos.distance_to(e.target) > 8.0:
				r["abort"] += 1
			var a: Array = anchor.get(e.id, [])
			if a.is_empty() or e.pos.distance_to(a[0]) > 4.0:
				anchor[e.id] = [e.pos, 0.0]
				continue
			if e.wait <= 0.0 and e.emote == 0:
				a[1] = float(a[1]) + DT
			if float(a[1]) >= STUCK_T:
				r["stuck"] += 1
				if r["examples"].size() < 6:
					r["examples"].append("STUCK npc=%d pos=%s tile=%s target=%s path=%d" % [e.id, e.pos, MapData.tile_at(e.pos), e.target, e.path.size()])
				anchor[e.id] = [e.pos, -100000.0]
	r["winner"] = String(gs.last_result.get("winner", "timeout"))
	r["end_t"] = _elapsed()
	r["seen_frac"] = seen_t / maxf(0.001, hider_t)
	r["bush_frac"] = bush_t / maxf(0.001, hider_t)
	r["danger_frac"] = danger_t / maxf(0.001, hider_t)
	r["seeker_still"] = still_t / maxf(0.001, play_t)
	r["step_us"] = float(us_total) / maxf(1, steps)
	# RESULT → LOBBY 넘기기 (다음 start_round가 ents를 새로 만든다)
	gs.phase = GameServer.Phase.LOBBY


func _snapshot_pre() -> void:
	pre.clear()
	for e: GameServer.Ent in gs.ents.values():
		if e.kind == GameServer.Kind.SEEKER:
			continue
		pre[e.id] = {"alive": e.alive, "emote": e.emote, "gauge": e.gauge, "path": e.path.size(), "wait": e.wait}


func _on_event(ev: Dictionary) -> void:
	if gs == null or gs.phase == GameServer.Phase.LOBBY:
		return
	match String(ev.get("type", "")):
		"shot":
			r["shots"] += 1
			if String(ev["hit"]) == "hider":
				r["shots_hider"] += 1
		"miss":
			r["miss"] += 1
		"catch":
			r["catches"] += 1
			if r["first_catch"] < 0.0:
				r["first_catch"] = _elapsed()
		"music":
			var id := int(ev.get("id", 0))
			var h: GameServer.Ent = gs.ents.get(id)
			var sk := gs._seeker()
			if h == null or sk == null:
				return
			var g := float(pre.get(id, {}).get("gauge", 0.0))
			if g >= 99.0:
				r["burst_full"] += 1
			else:
				r["burst_early"] += 1
			if gs.can_see(sk, h):
				r["burst_seen"] += 1
			else:
				r["burst_unseen"] += 1
				if h.pos.distance_to(sk.pos) < GameServer.SOUND_R:
					r["burst_heard"] += 1
					r["chase_n"] += 1
					chase.append(id)
					if r["first_cue"] < 0.0:
						r["first_cue"] = _elapsed()
			if h.pos.distance_to(sk.pos) < GameServer.SOUND_R and sk.stun <= 0.0:
				sound_check = true


## 8명 방을 흉내 내 스냅숏 한 번 만드는 비용과 can_see 한 번 비용을 잰다.
func _bench_snapshots() -> Dictionary:
	gs.start_round()
	for e: GameServer.Ent in gs.ents.values():
		if e.peer == 1:
			e.peer = 0
			e.bot = true
	var t := 0.0
	while t < 40.0:
		gs._physics_process(DT)
		t += DT
	var viewers: Array[int] = []
	for e: GameServer.Ent in gs.ents.values():
		if e.kind != GameServer.Kind.NPC:
			viewers.append(e.id)
	var saved := gs.players.duplicate(true)
	for k in 8:
		gs.players[100 + k] = {"name": "v%d" % k, "score": 0, "spec": viewers[k % viewers.size()]}
	var t0 := Time.get_ticks_usec()
	for _i in 60:
		gs._send_snapshots()
	var snap_us := float(Time.get_ticks_usec() - t0) / 60.0
	gs.players = saved
	var sk := gs._seeker()
	var all: Array = gs.ents.values()
	var t1 := Time.get_ticks_usec()
	var calls := 0
	for _i in 50:
		for e: GameServer.Ent in all:
			gs.can_see(sk, e)
			calls += 1
	var cs_us := float(Time.get_ticks_usec() - t1) / calls
	gs.phase = GameServer.Phase.LOBBY
	return {"snap_us": snap_us, "cansee_us": cs_us}
