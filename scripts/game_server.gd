extends Node
class_name GameServer
## 권한 시뮬레이션. 온라인에서는 전용 서버에서, 솔로에서는 내 브라우저 안에서 돈다.

const WALK := 34.0
const SEEK := 66.0
const NPC_COUNT := 34
const ROUND_TIME := 150.0
const HIDE_TIME := 7.0
const GAUGE_TIME := 22.0
const EARLY_MIN := 35.0
const CATCH_RANGE := 24.0
const CLICK_RANGE := 46.0
const CATCH_COOLDOWN := 0.6
const GUN_RANGE := 175.0 # 총알이 날아가는 거리
const GUN_COOLDOWN := 0.9 # 다음 발사까지
const GUN_HIT_R := 8.0 # 총알 궤적에서 이만큼 가까우면 맞는다
const STUN_TIME := 2.5
const RESULT_TIME := 7.0
const SNAP_RATE := 15.0
const OUTFITS := 12
const SEEKER_OUTFIT := 31
const SPREAD_R := 54.0 # 흥 전염 반경
const SPREAD_MAX := 4 # 한 번에 따라 추는 최대 인원
const SPREAD_RELIEF := 40.0 # 전염으로 따라 추면 해소되는 흥
const AIM_TURN := 7.0 # 손전등 회전 속도(라디안/초)

enum Phase { LOBBY, HIDING, PLAYING, RESULT }
enum Kind { NPC, HIDER, SEEKER }


class Ent:
	var id := 0
	var pos := Vector2.ZERO
	var target := Vector2.ZERO
	var wait := 0.0
	var facing := 1
	var moving := false
	var outfit := 0
	var kind := 0
	var peer := 0 # 0이면 AI(NPC 또는 봇)
	var bot := false
	var alive := true
	var emote := 0
	var emote_t := 0.0
	var spin_center := Vector2.ZERO
	var gauge := 0.0
	var stun := 0.0
	var cooldown := 0.0
	var input := Vector2.ZERO
	var move_run := 0.0
	var name := ""
	var emotes_done := 0
	var aim := 0.0 # 술래 손전등 방향
	var aim_input := Vector2.ZERO
	var pending_emote := 0 # 전염으로 곧 따라 출 행동
	var pending_t := 0.0
	# 봇 술래용
	var suspicion := {}
	var chase := 0


var solo := false
var solo_role := "seeker"
var phase := Phase.LOBBY
var players := {} # peer -> {"name": String, "score": int}
var join_order: Array[int] = []
var host_peer := 0
var seeker_turn := 0
var ents := {} # id -> Ent
var next_id := 1
var time_left := 0.0
var phase_t := 0.0
var party_t := 0.0
var snap_acc := 0.0
var rng := RandomNumberGenerator.new()
var last_result := {}
var map_seed := 0


func _ready() -> void:
	rng.randomize()
	set_physics_process(true)


# ---------------------------------------------------------------- 방/로비

func setup_online() -> void:
	solo = false
	phase = Phase.LOBBY


func setup_solo(player_name: String, role: String) -> void:
	solo = true
	solo_role = role
	players.clear()
	join_order.clear()
	add_player(1, player_name)
	start_round()


func add_player(peer: int, player_name: String) -> void:
	var clean := player_name.strip_edges().substr(0, 10)
	if clean.is_empty():
		clean = "손님%d" % (peer % 1000)
	players[peer] = {"name": clean, "score": 0}
	if not join_order.has(peer):
		join_order.append(peer)
	if host_peer == 0 or not players.has(host_peer):
		host_peer = peer
	if phase == Phase.LOBBY:
		broadcast_lobby()
	else:
		# 진행 중에 들어오면 관전자로 라운드 정보를 받는다
		Net.send_to(peer, "cl_round_start", [round_info_for(peer)])
		broadcast_lobby()


func remove_player(peer: int) -> void:
	players.erase(peer)
	join_order.erase(peer)
	if host_peer == peer:
		host_peer = join_order[0] if join_order.size() > 0 else 0
	for e: Ent in ents.values():
		if e.peer == peer:
			# 나간 사람의 캐릭터는 AI가 대신 움직인다
			e.peer = 0
			e.bot = true
	if players.is_empty() and phase != Phase.LOBBY:
		phase = Phase.LOBBY
		ents.clear()
	broadcast_lobby()


func lobby_state() -> Dictionary:
	var list: Array = []
	for p: int in join_order:
		if players.has(p):
			list.append({"peer": p, "name": players[p]["name"], "score": players[p]["score"], "host": p == host_peer})
	return {"players": list, "phase": phase, "host": host_peer, "solo": solo, "min_players": 2}


func broadcast_lobby() -> void:
	var st := lobby_state()
	for p: int in players.keys():
		Net.send_to(p, "cl_lobby", [st])


func request_start(peer: int) -> void:
	if solo:
		start_round()
		return
	if peer != host_peer or phase != Phase.LOBBY:
		return
	if players.size() < 2:
		Net.send_to(peer, "cl_event", [{"type": "msg", "text": "2명 이상 모여야 시작할 수 있어요"}])
		return
	start_round()


# ---------------------------------------------------------------- 라운드

func start_round() -> void:
	ents.clear()
	next_id = 1
	map_seed = rng.randi_range(1, 2000000000)
	MapData.set_seed(map_seed)
	var order: Array[int] = []
	for p: int in join_order:
		if players.has(p):
			order.append(p)
	var seeker_peer := -1
	if solo:
		seeker_peer = 1 if solo_role == "seeker" else 0
	else:
		seeker_peer = order[seeker_turn % order.size()]
		seeker_turn += 1

	var spots: Array[Vector2] = []
	var take_spot := func() -> Vector2:
		var p := MapData.random_free_point(rng)
		for _i in 40:
			var ok := true
			for s: Vector2 in spots:
				if s.distance_to(p) < 18:
					ok = false
					break
			if ok:
				break
			p = MapData.random_free_point(rng)
		spots.append(p)
		return p

	# 술래
	var seeker := _new_ent(Kind.SEEKER, MapData.resolve(MapData.center + Vector2(0, 40)))
	seeker.outfit = SEEKER_OUTFIT
	if seeker_peer > 0:
		seeker.peer = seeker_peer
		seeker.name = players[seeker_peer]["name"]
	else:
		seeker.bot = true
		seeker.name = "AI 술래"
	# 도망자(사람)
	for p: int in order:
		if p == seeker_peer:
			continue
		var h := _new_ent(Kind.HIDER, take_spot.call())
		h.peer = p
		h.name = players[p]["name"]
	# 솔로 봇 도망자
	if solo:
		var bots := 3 if solo_role == "seeker" else 2
		for _b in bots:
			var h := _new_ent(Kind.HIDER, take_spot.call())
			h.bot = true
			h.name = "AI 도망자"
	# NPC 군중
	for _n in NPC_COUNT:
		_new_ent(Kind.NPC, take_spot.call())
	for e: Ent in ents.values():
		if e.kind != Kind.SEEKER:
			e.outfit = rng.randi_range(0, OUTFITS - 1)
		e.target = e.pos
		e.wait = rng.randf_range(0.0, 2.5)
		e.facing = 1 if rng.randf() < 0.5 else -1
		if e.kind == Kind.HIDER:
			e.gauge = rng.randf_range(0.0, 25.0)

	phase = Phase.HIDING
	phase_t = HIDE_TIME
	time_left = ROUND_TIME
	party_t = rng.randf_range(28.0, 38.0)
	for p: int in players.keys():
		Net.send_to(p, "cl_round_start", [round_info_for(p)])


func _new_ent(kind: int, pos: Vector2) -> Ent:
	var e := Ent.new()
	e.id = next_id
	next_id += 1
	e.kind = kind
	e.pos = pos
	ents[e.id] = e
	return e


func round_info_for(peer: int) -> Dictionary:
	var list: Array = []
	for e: Ent in ents.values():
		list.append([e.id, e.outfit])
	var mine := _ent_of(peer)
	var role := "spectator"
	var my_id := 0
	if mine != null:
		my_id = mine.id
		role = "seeker" if mine.kind == Kind.SEEKER else "hider"
	var seeker_id := 0
	var seeker_name := ""
	for e: Ent in ents.values():
		if e.kind == Kind.SEEKER:
			seeker_id = e.id
			seeker_name = e.name
	return {
		"ents": list, "my_id": my_id, "role": role, "seeker_id": seeker_id, "seeker_name": seeker_name,
		"time": ROUND_TIME, "hide_time": HIDE_TIME, "solo": solo, "hiders": _hiders_left(), "map_seed": map_seed,
	}


func _ent_of(peer: int) -> Ent:
	if peer <= 0:
		return null
	for e: Ent in ents.values():
		if e.peer == peer:
			return e
	return null


func _hiders_left() -> int:
	var n := 0
	for e: Ent in ents.values():
		if e.kind == Kind.HIDER and e.alive:
			n += 1
	return n


# ---------------------------------------------------------------- 입력

func on_input(peer: int, dir: Vector2, aim: Vector2 = Vector2.ZERO) -> void:
	var e := _ent_of(peer)
	if e == null:
		return
	if dir.length() > 1.0:
		dir = dir.normalized()
	e.input = dir
	e.aim_input = aim


## 도망자: 흥 터뜨리기. 술래: 총 쏘기 (target_id가 있으면 그 사람 쪽, dir이 있으면 그 방향, 없으면 손전등 방향)
func on_action(peer: int, target_id: int, dir: Vector2 = Vector2.ZERO) -> void:
	var e := _ent_of(peer)
	if e == null or not e.alive:
		return
	if e.kind == Kind.HIDER:
		_hider_burst(e, false)
	elif e.kind == Kind.SEEKER:
		if target_id > 0 and ents.has(target_id):
			dir = (ents[target_id] as Ent).pos - e.pos
		_seeker_shoot(e, dir)


func _hider_burst(e: Ent, forced: bool) -> void:
	if phase != Phase.PLAYING or e.emote != 0:
		return
	if not forced and e.gauge < EARLY_MIN:
		return
	_start_emote(e, Emotes.FUNNY[rng.randi_range(0, Emotes.FUNNY.size() - 1)])
	e.gauge = 0.0
	e.emotes_done += 1
	if e.peer > 0 and players.has(e.peer):
		players[e.peer]["score"] += 5
		var info: Dictionary = Emotes.INFO[e.emote]
		var txt := ("흥 폭발! %s" if forced else "흥 발산! %s") % info["name"]
		Net.send_to(e.peer, "cl_event", [{"type": "msg", "text": txt}])


## spread: 이 행동이 주변으로 전염되는가 (먼저 시작한 사람만 퍼뜨린다)
func _start_emote(e: Ent, id: int, spread: bool = true) -> void:
	e.emote = id
	e.emote_t = Emotes.duration(id)
	e.spin_center = e.pos
	e.moving = false
	e.pending_emote = 0
	if id == Emotes.STUNNED or id == Emotes.CONFUSED:
		return
	# 봇 술래는 자기 눈에 보인 '처음 시작한 사람'만 기억한다
	if spread:
		for s: Ent in ents.values():
			if s.kind == Kind.SEEKER and s.bot and s.pos.distance_to(e.pos) < 230 \
					and MapData.seeker_sees(s.pos, s.aim, e.pos):
				s.suspicion[e.id] = float(s.suspicion.get(e.id, 0.0)) + 1.0
	# 흥이 터지면 음악 소리가 난다: 봇 술래는 대충 그쪽으로 간다 (정확한 위치는 모름)
	if spread and e.kind == Kind.HIDER:
		for s: Ent in ents.values():
			if s.kind == Kind.SEEKER and s.bot and s.pos.distance_to(e.pos) < 420.0:
				s.target = MapData.resolve(e.pos + Vector2(rng.randf_range(-80, 80), rng.randf_range(-60, 60)))
				s.wait = 0.0
				s.move_run = 0.0
	if not spread or not Emotes.FUNNY.has(id):
		return
	# 흥은 전염된다: 근처 사람들이 조금 늦게 같은 춤을 따라 춘다
	var near: Array[Ent] = []
	for o: Ent in ents.values():
		if o == e or not o.alive or o.kind != Kind.HIDER or o.emote != 0 or o.pending_emote != 0:
			continue
		if o.pos.distance_to(e.pos) < SPREAD_R:
			near.append(o)
	near.sort_custom(func(a: Ent, b: Ent) -> bool: return a.pos.distance_to(e.pos) < b.pos.distance_to(e.pos))
	var n := 0
	for o: Ent in near:
		if n >= SPREAD_MAX:
			break
		if rng.randf() < 0.85:
			o.pending_emote = id
			o.pending_t = rng.randf_range(0.3, 0.8)
			n += 1


## 술래 총: 손전등 방향(또는 dir)으로 총알이 날아가 처음 닿는 사람을 맞힌다. 나무 기둥·노점 등은 총알을 막는다.
func _seeker_shoot(s: Ent, dir: Vector2) -> void:
	if phase != Phase.PLAYING or s.stun > 0.0 or s.cooldown > 0.0:
		return
	if dir.length() < 0.1:
		dir = Vector2.from_angle(s.aim)
	dir = dir.normalized()
	s.cooldown = GUN_COOLDOWN
	s.aim = dir.angle()
	s.facing = 1 if dir.x >= 0.0 else -1
	# 벽(장애물)까지 거리
	var reach := GUN_RANGE
	var t := 10.0
	while t < GUN_RANGE:
		if MapData.blocks_bullet(s.pos + dir * t + Vector2(0, -4)):
			reach = t
			break
		t += 3.0
	# 궤적에 가장 먼저 닿는 사람
	var best: Ent = null
	var best_t := reach
	for e: Ent in ents.values():
		if e == s or not e.alive:
			continue
		var v := e.pos - s.pos
		var along := v.dot(dir)
		if along < 4.0 or along > best_t:
			continue
		if absf(v.cross(dir)) < GUN_HIT_R:
			best = e
			best_t = along
	var end := s.pos + dir * best_t
	var hit := "none"
	if best != null:
		hit = "hider" if best.kind == Kind.HIDER else "npc"
	_broadcast_event({"type": "shot", "x0": s.pos.x, "y0": s.pos.y, "x1": end.x, "y1": end.y, "hit": hit})
	if best == null:
		return
	if best.kind == Kind.HIDER:
		best.alive = false
		best.emote = 0
		best.pending_emote = 0
		best.input = Vector2.ZERO
		if s.peer > 0 and players.has(s.peer):
			players[s.peer]["score"] += 30
		_broadcast_event({"type": "catch", "x": best.pos.x, "y": best.pos.y, "name": best.name, "left": _hiders_left()})
		if best.peer > 0:
			Net.send_to(best.peer, "cl_event", [{"type": "caught"}])
		s.suspicion.erase(best.id)
	else:
		# NPC를 쐈다: 술래 기절. NPC는 멀쩡하다(놀라서 잠깐 멈출 뿐)
		s.stun = STUN_TIME
		s.emote = Emotes.STUNNED
		s.emote_t = STUN_TIME
		s.input = Vector2.ZERO
		best.wait = maxf(best.wait, 1.2)
		best.target = best.pos
		s.suspicion.erase(best.id)
		_broadcast_event({"type": "miss", "x": best.pos.x, "y": best.pos.y})


func _broadcast_event(ev: Dictionary) -> void:
	for p: int in players.keys():
		Net.send_to(p, "cl_event", [ev])


# ---------------------------------------------------------------- 시뮬레이션

func _physics_process(delta: float) -> void:
	if phase == Phase.LOBBY:
		return
	if phase == Phase.HIDING:
		phase_t -= delta
		if phase_t <= 0.0:
			phase = Phase.PLAYING
			_broadcast_event({"type": "go"})
	elif phase == Phase.PLAYING:
		time_left -= delta
	elif phase == Phase.RESULT:
		phase_t -= delta
		if phase_t <= 0.0:
			phase = Phase.LOBBY
			ents.clear()
			broadcast_lobby()
			return

	if phase != Phase.RESULT:
		for e: Ent in ents.values():
			if e.alive:
				_step(e, delta)

	if phase == Phase.PLAYING:
		if _hiders_left() == 0:
			_end_round("seeker")
		elif time_left <= 0.0:
			_end_round("hiders")

	snap_acc += delta
	if snap_acc >= 1.0 / SNAP_RATE:
		snap_acc = 0.0
		_send_snapshots()


func _step(e: Ent, delta: float) -> void:
	e.cooldown = maxf(0.0, e.cooldown - delta)
	if e.pending_emote != 0:
		e.pending_t -= delta
		if e.pending_t <= 0.0:
			var id := e.pending_emote
			e.pending_emote = 0
			if e.emote == 0 and e.stun <= 0.0:
				_catch_vibe(e, id)
	if e.emote != 0:
		e.emote_t -= delta
		if Emotes.moves_in_circle(e.emote):
			var a := e.emote_t * 5.0
			e.pos = MapData.resolve(e.spin_center + Vector2(cos(a) * 10.0, sin(a) * 4.0))
			e.facing = 1 if sin(e.emote_t * 30.0) > 0.0 else -1
		if e.emote_t <= 0.0:
			e.emote = 0
			e.spin_center = e.pos
	if e.stun > 0.0:
		e.stun -= delta
		e.moving = false
		return

	var hiding_seeker := phase == Phase.HIDING and e.kind == Kind.SEEKER
	if e.kind == Kind.HIDER and phase == Phase.PLAYING and e.emote == 0:
		e.gauge += delta * 100.0 / GAUGE_TIME
		if e.gauge >= 100.0:
			_hider_burst(e, true)

	if e.emote != 0 or hiding_seeker:
		e.moving = false
		e.move_run = 0.0
		return

	var vel := Vector2.ZERO
	if e.peer > 0:
		vel = e.input * (SEEK if e.kind == Kind.SEEKER else WALK)
	elif e.kind == Kind.SEEKER:
		vel = _bot_seeker(e, delta)
	else:
		vel = _wander(e, delta)
		if e.kind == Kind.HIDER and e.bot and phase == Phase.PLAYING and e.gauge > 50.0 and not _seen_by_seeker(e):
			_hider_burst(e, true)

	if e.kind == Kind.SEEKER:
		var want := e.aim
		if e.aim_input.length() > 0.1:
			want = e.aim_input.angle()
		elif vel.length() > 0.5:
			want = vel.angle()
		e.aim = rotate_toward(e.aim, want, AIM_TURN * delta)
	if vel.length() > 0.5:
		var np := MapData.resolve(e.pos + vel * delta)
		e.moving = np.distance_to(e.pos) > 0.05
		if absf(vel.x) > 0.3:
			e.facing = 1 if vel.x > 0 else -1
		e.pos = np
		e.move_run += delta
	else:
		e.moving = false
		e.move_run = 0.0


## NPC와 봇 도망자: 목표점까지 걷고, 잠깐 멈추고, 가끔 웃긴 행동을 한다.
func _wander(e: Ent, delta: float) -> Vector2:
	if e.wait > 0.0:
		e.wait -= delta
		if e.wait <= 0.0:
			e.target = MapData.random_point_near(rng, e.pos, 30.0, 200.0)
		return Vector2.ZERO
	var to := e.target - e.pos
	if to.length() < 3.0 or e.move_run > 9.0:
		e.wait = rng.randf_range(0.6, 4.0)
		return Vector2.ZERO
	# 막혀서 못 가면 포기
	if e.move_run > 1.0 and e.moving == false:
		e.wait = rng.randf_range(0.3, 1.5)
		return Vector2.ZERO
	return to.normalized() * WALK


## 남의 춤에 휩쓸려 따라 춘다. 끝나는 시점은 처음 시작한 사람과 맞춘다.
func _catch_vibe(e: Ent, id: int) -> void:
	_start_emote(e, id, false)
	e.emote_t = maxf(1.2, e.emote_t - 0.5)
	if e.kind == Kind.HIDER and phase == Phase.PLAYING:
		var relief := minf(e.gauge, SPREAD_RELIEF)
		e.gauge -= relief
		if e.peer > 0 and relief > 1.0:
			Net.send_to(e.peer, "cl_event", [{"type": "msg", "text": "흥 전염! 같이 춤추며 흥 %d%% 해소" % int(relief)}])


func _seen_by_seeker(e: Ent) -> bool:
	for s: Ent in ents.values():
		if s.kind == Kind.SEEKER and MapData.seeker_sees(s.pos, s.aim, e.pos):
			return true
	return false


## 봇 술래: 수상한 행동(춤, 쉬지 않고 걷기)을 기억했다가 다가가서 잡는다.
func _bot_seeker(s: Ent, delta: float) -> Vector2:
	if phase != Phase.PLAYING:
		return Vector2.ZERO
	# 눈에 보이는 범위에서 의심도 갱신
	for e: Ent in ents.values():
		if e == s or not e.alive:
			continue
		var d := e.pos.distance_to(s.pos)
		if d > 200.0 or not MapData.seeker_sees(s.pos, s.aim, e.pos):
			continue
		var sus := float(s.suspicion.get(e.id, 0.0))
		if e.move_run > 7.0:
			sus += delta * 0.45 # 사람은 NPC보다 오래 쉬지 않고 걷는다
		if e.emote != 0 and e.emote != Emotes.CONFUSED:
			sus += delta * 0.25
		sus = maxf(0.0, sus - delta * 0.03)
		if sus > 0.0:
			s.suspicion[e.id] = sus
	# 가장 수상한 대상을 쫓는다
	var best_id := 0
	var best := 0.9
	for id: int in s.suspicion.keys():
		if not ents.has(id):
			continue
		var t: Ent = ents[id]
		if not t.alive:
			continue
		var score := float(s.suspicion[id]) - t.pos.distance_to(s.pos) / 400.0
		if score > best:
			best = score
			best_id = id
	if best_id != 0:
		var t: Ent = ents[best_id]
		var to := t.pos - s.pos
		if to.length() < GUN_RANGE * 0.7 and MapData.seeker_sees(s.pos, s.aim, t.pos):
			# 조준을 맞춘 뒤 쏜다 (사람처럼 약간 늦게)
			s.aim_input = to
			if absf(angle_difference(s.aim, to.angle())) < 0.12 and s.cooldown <= 0.0:
				_seeker_shoot(s, to + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6)))
			return Vector2.ZERO
		s.aim_input = Vector2.ZERO
		return to.normalized() * SEEK * 0.85
	# 아니면 순찰
	if s.wait > 0.0:
		s.wait -= delta
		s.aim_input = Vector2.from_angle(s.aim + delta * 2.5) # 멈춰서 손전등으로 둘러본다
		if s.wait <= 0.0:
			s.target = MapData.random_point_near(rng, s.pos, 80.0, 300.0)
			s.aim_input = Vector2.ZERO
		return Vector2.ZERO
	var to2 := s.target - s.pos
	var sweep := sin(Time.get_ticks_msec() / 1000.0 * 1.8 + float(s.id)) * 0.75
	s.aim_input = Vector2.from_angle(to2.angle() + sweep)
	if to2.length() < 4.0 or s.move_run > 8.0:
		s.wait = rng.randf_range(0.4, 1.5)
		# 가끔은 손전등 앞 아무나 쏴 본다
		if rng.randf() < 0.1:
			_seeker_shoot(s, Vector2.ZERO)
		return Vector2.ZERO
	return to2.normalized() * SEEK * 0.8


func _end_round(winner: String) -> void:
	phase = Phase.RESULT
	phase_t = RESULT_TIME
	var survivors: Array = []
	for e: Ent in ents.values():
		if e.kind == Kind.HIDER and e.alive:
			survivors.append(e.name)
			if e.peer > 0 and players.has(e.peer):
				players[e.peer]["score"] += 50
	var seeker_name := ""
	for e: Ent in ents.values():
		if e.kind == Kind.SEEKER:
			seeker_name = e.name
	last_result = {"type": "end", "winner": winner, "survivors": survivors, "seeker": seeker_name, "lobby": lobby_state()}
	_broadcast_event(last_result)


func _send_snapshots() -> void:
	var seeker: Ent = null
	for e: Ent in ents.values():
		if e.kind == Kind.SEEKER:
			seeker = e
	var full := PackedInt32Array()
	var dark := PackedInt32Array() # 술래에게 보내는 버전: 어둠 속은 실루엣만
	for e: Ent in ents.values():
		if not e.alive:
			continue
		var bits := 0
		if e.facing > 0:
			bits |= 1
		if e.moving:
			bits |= 2
		bits |= (e.emote & 15) << 2
		full.append_array([e.id, int(round(e.pos.x * 4.0)), int(round(e.pos.y * 4.0)), bits])
		var dbits := bits
		if seeker != null and e != seeker and not MapData.seeker_sees(seeker.pos, seeker.aim, e.pos):
			dbits = bits & 3
			dbits |= 64 # 실루엣
			if e.emote != 0:
				dbits |= 128 # 어둠 속 반짝임: 뭔가 하고 있다는 것만 보인다
		dark.append_array([e.id, int(round(e.pos.x * 4.0)), int(round(e.pos.y * 4.0)), dbits])
	var aim := seeker.aim if seeker != null else 0.0
	for p: int in players.keys():
		var me := {"phase": phase, "time": maxf(0.0, time_left), "hide": maxf(0.0, phase_t), "left": _hiders_left(), "aim": aim}
		var e := _ent_of(p)
		var view := full
		if e != null:
			me["alive"] = e.alive
			me["gauge"] = e.gauge
			me["stun"] = maxf(0.0, e.stun)
			me["cool"] = maxf(0.0, e.cooldown)
			if e == seeker:
				view = dark
		Net.send_to(p, "cl_snap", [view, me])
