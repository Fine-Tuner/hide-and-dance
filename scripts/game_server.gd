extends Node
class_name GameServer
## 권한 시뮬레이션. 온라인에서는 방장 브라우저(또는 전용 서버)에서, 솔로에서는 내 브라우저 안에서 돈다.
## 수치는 docs/design_review.md(기획 검토)를 따른다.

# 이동 (px/초)
const WALK := 34.0 # NPC·도망자 걷기 (같아야 한다)
const RUN := 60.0 # 도망자 달리기 (NPC는 절대 안 뛴다)
const SEEK := 60.0 # 술래 걷기
const SEEK_RUN := 84.0 # 술래 달리기
# 스태미나
const DRAIN_HIDER := 28.0
const DRAIN_SEEKER := 20.0
const REGEN_HIDER := 18.0
const REGEN_SEEKER := 15.0
const STAM_DELAY := 1.2 # 달리기 멈추고 회복 시작까지
const EXHAUST_HIDER := 1.6
const EXHAUST_SEEKER := 2.0
const EXHAUST_SPEED_HIDER := 24.0
const EXHAUST_SPEED_SEEKER := 40.0
const RUN_RESUME := 35.0 # 탈진 뒤 이만큼 차야 다시 달릴 수 있다
# 시야 (어몽어스식, 벽에 가림)
const VR_SEEKER := 128.0
const VR_SEEKER_FINAL := 144.0
const VR_SEEKER_STUN := 64.0
const VR_HIDER := 104.0
const LAMP_R := 40.0 # 가로등 불빛 안 사람은
const LAMP_BONUS := 40.0 # 시야 +40까지 보인다
const SOUND_R := 300.0 # 흥 음악이 들리는 거리 = 심장 박동이 시작되는 거리
const STEP_R := 160.0 # 달리는 발소리가 보이는 거리
# 라운드
const NPC_COUNT := 40
const HOT_RATIO := 0.6 # NPC 목적지 중 명소 비율
const BUSH_LOITER := 0.2 # NPC가 수풀에 머무는 비율
const ROUND_TIME := 150.0
const HIDE_TIME := 10.0
const FINAL_TIME := 30.0 # 통금: 사이렌, 흥 빨리, 술래 시야 넓게
const LAST_PUSH := 12.0 # 남은 12초: 생존자 흥 최소 75
const EARLY_MIN := 35.0
# 총
const GUN_RANGE := 128.0 # = 술래 시야. 안 보이는 사람은 맞지 않는다
const GUN_COOLDOWN := 0.9
const GUN_HIT_R := 9.0
const BODY := Vector2(0, -10) # 총알 높이: 발 위 10px (몸통)
const STUN_TIME := 2.0
const STUN_REPEAT := 3.5 # 12초 안에 또 헛방이면
const STUN_REPEAT_WINDOW := 12.0
const SHOT_FREEZE_R := 80.0 # 총소리에 주변 NPC가 멈춰서 술래를 본다
const RESULT_TIME := 7.0
const SNAP_RATE := 15.0
const OUTFITS := 12
const SEEKER_OUTFIT := 31
const SPREAD_R := 54.0
const SPREAD_MAX := 4
const SPREAD_RELIEF := 40.0
const AIM_TURN := 9.0

enum Phase { LOBBY, HIDING, PLAYING, RESULT }
enum Kind { NPC, HIDER, SEEKER }


class Ent:
	var id := 0
	var pos := Vector2.ZERO
	var target := Vector2.ZERO
	var path: Array[Vector2] = []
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
	var aim := 0.0
	var aim_input := Vector2.ZERO
	var stamina := 100.0
	var run_input := false
	var running := false
	var exhaust := 0.0
	var rest := 0.0
	var pending_emote := 0
	var pending_t := 0.0
	var last_miss := -100.0
	var step_t := 0.0 # 발소리 표시 간격
	var seen_at := {} # 봇 술래: 의심 대상을 마지막으로 본 곳
	# 봇 술래용
	var suspicion := {}


var solo := false
var solo_role := "seeker"
var phase := Phase.LOBBY
var players := {} # peer -> {"name", "score", "spec"}
var join_order: Array[int] = []
var host_peer := 0
var seeker_turn := 0
var ents := {} # id -> Ent
var next_id := 1
var time_left := 0.0
var phase_t := 0.0
var snap_acc := 0.0
var rng := RandomNumberGenerator.new()
var last_result := {}
var map_seed := 0
var final_sent := false
var push_sent := false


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
	players[peer] = {"name": clean, "score": 0, "spec": 0}
	if not join_order.has(peer):
		join_order.append(peer)
	if host_peer == 0 or not players.has(host_peer):
		host_peer = peer
	if phase == Phase.LOBBY:
		broadcast_lobby()
	else:
		Net.send_to(peer, "cl_round_start", [round_info_for(peer)])
		broadcast_lobby()


func remove_player(peer: int) -> void:
	players.erase(peer)
	join_order.erase(peer)
	if host_peer == peer:
		host_peer = join_order[0] if join_order.size() > 0 else 0
	for e: Ent in ents.values():
		if e.peer == peer:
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
			players[p]["spec"] = 0
	var seeker_peer := -1
	if solo:
		seeker_peer = 1 if solo_role == "seeker" else 0
	else:
		seeker_peer = order[seeker_turn % order.size()]
		seeker_turn += 1

	var spots: Array[Vector2] = []
	var take_spot := func(hot: bool) -> Vector2:
		var p := MapData.random_hot_point(rng) if hot else MapData.random_free_point(rng)
		for _i in 40:
			var ok := p.distance_to(MapData.center) > 90.0
			for s: Vector2 in spots:
				if s.distance_to(p) < 14:
					ok = false
					break
			if ok:
				break
			p = MapData.random_free_point(rng)
		spots.append(p)
		return p

	var seeker := _new_ent(Kind.SEEKER, MapData.resolve(MapData.center))
	seeker.outfit = SEEKER_OUTFIT
	if seeker_peer > 0:
		seeker.peer = seeker_peer
		seeker.name = players[seeker_peer]["name"]
	else:
		seeker.bot = true
		seeker.name = "AI 술래"
	for p: int in order:
		if p == seeker_peer:
			continue
		var h := _new_ent(Kind.HIDER, take_spot.call(false))
		h.peer = p
		h.name = players[p]["name"]
	if solo:
		var bots := 3 if solo_role == "seeker" else 2
		for _b in bots:
			var h := _new_ent(Kind.HIDER, take_spot.call(false))
			h.bot = true
			h.name = "AI 도망자"
	for _n in NPC_COUNT:
		_new_ent(Kind.NPC, take_spot.call(rng.randf() < HOT_RATIO))
	# id 순서로 도망자를 알아낼 수 없게 섞는다
	var all: Array = ents.values()
	var ids: Array = range(all.size())
	ids.shuffle()
	ents.clear()
	for i in all.size():
		var e: Ent = all[i]
		e.id = 100 + int(ids[i]) * 7 + rng.randi_range(0, 6)
		while ents.has(e.id):
			e.id += 1
		ents[e.id] = e
	for e: Ent in ents.values():
		if e.kind != Kind.SEEKER:
			e.outfit = rng.randi_range(0, OUTFITS - 1)
		e.target = e.pos
		e.wait = rng.randf_range(0.0, 2.5)
		e.facing = 1 if rng.randf() < 0.5 else -1
		if e.kind == Kind.HIDER:
			e.gauge = rng.randf_range(15.0, 45.0)

	phase = Phase.HIDING
	final_sent = false
	push_sent = false
	phase_t = HIDE_TIME
	time_left = ROUND_TIME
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
		"time": ROUND_TIME, "hide_time": HIDE_TIME, "solo": solo, "hiders": _hiders_left(),
		"map_seed": map_seed, "map_name": MapData.map_name, "map_desc": MapData.map_desc,
	}


func _ent_of(peer: int) -> Ent:
	if peer <= 0:
		return null
	for e: Ent in ents.values():
		if e.peer == peer:
			return e
	return null


func _seeker() -> Ent:
	for e: Ent in ents.values():
		if e.kind == Kind.SEEKER:
			return e
	return null


func _hiders_left() -> int:
	var n := 0
	for e: Ent in ents.values():
		if e.kind == Kind.HIDER and e.alive:
			n += 1
	return n


# ---------------------------------------------------------------- 시야

## 지금 이 사람의 시야 반경
func vision_r(v: Ent) -> float:
	if v.kind == Kind.SEEKER:
		if v.stun > 0.0:
			return VR_SEEKER_STUN
		return VR_SEEKER_FINAL if final_sent else VR_SEEKER
	return VR_HIDER


## viewer가 e를 볼 수 있나: 원형 시야 + 벽 가림 + 수풀(가만히 있으면 40px 밖에선 안 보임, 흥은 못 가림) + 가로등
func can_see(viewer: Ent, e: Ent) -> bool:
	if viewer == e:
		return true
	var vr := vision_r(viewer)
	var d := viewer.pos.distance_to(e.pos)
	if d > vr + LAMP_BONUS:
		return false # 대부분 여기서 끝난다 (싸다)
	if d > vr and not MapData.near_lamp(e.pos, LAMP_R):
		return false
	if MapData.is_bush(e.pos) and d > MapData.BUSH_R and e.emote == 0:
		return false
	return MapData.has_los(viewer.pos + Vector2(0, -6), e.pos + Vector2(0, -6))


# ---------------------------------------------------------------- 입력

func on_input(peer: int, dir: Vector2, aim: Vector2 = Vector2.ZERO, run: bool = false) -> void:
	var e := _ent_of(peer)
	if e == null:
		return
	if dir.length() > 1.0:
		dir = dir.normalized()
	e.input = dir
	e.aim_input = aim
	e.run_input = run


## 도망자: 흥 터뜨리기. 술래: 총 쏘기 (target_id 쪽, 또는 dir 방향, 없으면 조준 방향)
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


## 관전자: 누구 시점으로 볼지 (0이면 술래)
func on_spectate(peer: int, target_id: int) -> void:
	if not players.has(peer):
		return
	if target_id == -1:
		# 다음 사람: 술래 → 살아 있는 도망자들 → 술래 ...
		var cands: Array[int] = []
		var sk := _seeker()
		if sk != null:
			cands.append(sk.id)
		for e: Ent in ents.values():
			if e.kind == Kind.HIDER and e.alive:
				cands.append(e.id)
		if cands.is_empty():
			return
		var cur: int = players[peer]["spec"]
		if cur == 0 and sk != null:
			cur = sk.id
		var i := cands.find(cur)
		players[peer]["spec"] = cands[(i + 1) % cands.size()]
		return
	if target_id > 0 and ents.has(target_id) and (ents[target_id] as Ent).alive and (ents[target_id] as Ent).kind != Kind.NPC:
		players[peer]["spec"] = target_id
	else:
		players[peer]["spec"] = 0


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


## spread: 처음 시작한 사람만 퍼뜨린다 (소리·전염·봇 술래 의심)
func _start_emote(e: Ent, id: int, spread: bool = true) -> void:
	e.emote = id
	e.emote_t = Emotes.duration(id)
	e.spin_center = e.pos
	e.moving = false
	e.pending_emote = 0
	e.path.clear()
	if id == Emotes.STUNNED or id == Emotes.CONFUSED:
		return
	if not spread:
		return
	for s: Ent in ents.values():
		if s.kind == Kind.SEEKER and s.bot and can_see(s, e):
			s.suspicion[e.id] = float(s.suspicion.get(e.id, 0.0)) + 1.0
	if e.kind == Kind.HIDER:
		# 흥 음악: 300px 안이면 시야 밖에서도 들린다 (클라이언트가 방향 표시)
		_send_music(e)
		for s: Ent in ents.values():
			if s.kind == Kind.SEEKER and s.bot and s.pos.distance_to(e.pos) < SOUND_R:
				var guess := MapData.random_point_near(rng, e.pos, 0.0, 60.0)
				s.path = MapData.find_path(s.pos, guess)
				s.target = guess
				s.wait = 0.0
				s.move_run = 0.0
	if not Emotes.FUNNY.has(id):
		return
	# 흥은 전염된다: 근처 도망자가 조금 늦게 같은 춤을 따라 춘다 (NPC는 안 한다)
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


## 술래 총: 처음 닿는 '보이는' 사람을 맞힌다. 벽·나무·노점·벤치·가로등이 막는다.
func _seeker_shoot(s: Ent, dir: Vector2) -> void:
	if phase != Phase.PLAYING or s.stun > 0.0 or s.cooldown > 0.0:
		return
	if dir.length() < 0.1:
		dir = Vector2.from_angle(s.aim)
	dir = dir.normalized()
	s.cooldown = GUN_COOLDOWN
	s.aim = dir.angle()
	s.facing = 1 if dir.x >= 0.0 else -1
	# 총은 몸 높이(발 위 10px)에서 몸 높이로 날아간다. 사거리 = 지금 시야 (보이면 맞힐 수 있다)
	var range_now := maxf(GUN_RANGE, vision_r(s))
	var origin := s.pos + BODY
	var reach := range_now
	var t := 8.0
	while t < range_now:
		if MapData.blocks_bullet(origin + dir * t + Vector2(0, 6)):
			reach = t
			break
		t += 3.0
	var best: Ent = null
	var best_t := reach
	for e: Ent in ents.values():
		if e == s or not e.alive or not can_see(s, e):
			continue
		var v := (e.pos + BODY) - origin
		var along := v.dot(dir)
		if along < 4.0 or along > best_t:
			continue
		if absf(v.cross(dir)) < GUN_HIT_R:
			best = e
			best_t = along
	var end := s.pos + dir * best_t # (클라이언트가 몸 높이로 그린다)
	var hit := "none"
	if best != null:
		hit = "hider" if best.kind == Kind.HIDER else "npc"
	_broadcast_event({"type": "shot", "x0": s.pos.x, "y0": s.pos.y, "x1": end.x, "y1": end.y, "hit": hit})
	# 총소리: 주변 NPC가 멈춰서 술래 쪽을 본다 (안 멈추는 사람이 단서)
	for e: Ent in ents.values():
		if e.kind == Kind.NPC and e.alive and e.pos.distance_to(s.pos) < SHOT_FREEZE_R:
			e.wait = maxf(e.wait, 1.2)
			e.path.clear()
			e.target = e.pos
			e.facing = 1 if s.pos.x >= e.pos.x else -1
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
		var now := ROUND_TIME - time_left
		var dur := STUN_REPEAT if now - s.last_miss < STUN_REPEAT_WINDOW else STUN_TIME
		s.last_miss = now
		s.stun = dur
		s.emote = Emotes.STUNNED
		s.emote_t = dur
		s.input = Vector2.ZERO
		best.wait = maxf(best.wait, 1.2)
		best.path.clear()
		s.suspicion.erase(best.id)
		_broadcast_event({"type": "miss", "x": best.pos.x, "y": best.pos.y, "dur": dur})


## 흥 음악: 소리 반경(300) 안에 있는 사람에게만 보낸다. 정확한 위치 대신 ±24px 흐린 위치와 "보이는지"만.
func _send_music(e: Ent) -> void:
	var sk := _seeker()
	for p: int in players.keys():
		var me_e := _ent_of(p)
		var viewer: Ent = me_e if me_e != null and me_e.alive else sk
		if viewer == null or viewer == e or viewer.pos.distance_to(e.pos) > SOUND_R:
			continue
		var fuzz := Vector2(rng.randf_range(-24, 24), rng.randf_range(-24, 24))
		Net.send_to(p, "cl_event", [{"type": "music", "x": e.pos.x + fuzz.x, "y": e.pos.y + fuzz.y, "seen": can_see(viewer, e)}])


func _broadcast_event(ev: Dictionary) -> void:
	for p: int in players.keys():
		Net.send_to(p, "cl_event", [ev])


# ---------------------------------------------------------------- 시뮬레이션

func _gauge_time() -> float:
	var elapsed := ROUND_TIME - time_left
	if final_sent:
		return 15.0
	return 24.0 if elapsed < 60.0 else 20.0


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
		if time_left <= FINAL_TIME and not final_sent:
			final_sent = true
			_broadcast_event({"type": "final"})
		if time_left <= LAST_PUSH and not push_sent:
			push_sent = true
			for e: Ent in ents.values():
				if e.kind == Kind.HIDER and e.alive and e.emote == 0:
					e.gauge = maxf(e.gauge, 75.0)
			_broadcast_event({"type": "push"})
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
	e.step_t = maxf(0.0, e.step_t - delta)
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
		e.running = false
		return

	if e.kind == Kind.HIDER and phase == Phase.PLAYING and e.emote == 0:
		e.gauge += delta * 100.0 / _gauge_time()
		if e.gauge >= 100.0:
			_hider_burst(e, true)

	if e.emote != 0 or (phase == Phase.HIDING and e.kind == Kind.SEEKER):
		e.moving = false
		e.running = false
		e.move_run = 0.0
		return

	var dir := Vector2.ZERO
	if e.peer > 0:
		dir = e.input
	elif e.kind == Kind.SEEKER:
		dir = _bot_seeker(e, delta)
	else:
		dir = _wander(e, delta)
		if e.kind == Kind.HIDER and e.bot and phase == Phase.PLAYING and e.gauge > 50.0 and not _seen_by_seeker(e):
			_hider_burst(e, true)
	var speed := _speed(e, delta, dir.length() > 0.1)

	if e.kind == Kind.SEEKER:
		var want := e.aim
		if e.aim_input.length() > 0.1:
			want = e.aim_input.angle()
		elif dir.length() > 0.1:
			want = dir.angle()
		e.aim = rotate_toward(e.aim, want, AIM_TURN * delta)
	var vel := dir.limit_length(1.0) * speed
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


## 걷기/달리기/탈진 속도와 스태미나. NPC는 늘 걷는다.
func _speed(e: Ent, delta: float, wants_move: bool) -> float:
	if e.kind == Kind.NPC:
		return WALK
	var seeker := e.kind == Kind.SEEKER
	var walk := SEEK if seeker else WALK
	e.exhaust = maxf(0.0, e.exhaust - delta)
	if phase == Phase.HIDING:
		# 숨는 시간에는 마음껏 달려도 지치지 않는다
		e.running = e.run_input and wants_move
		e.stamina = 100.0
		return RUN if e.running else walk
	var can_run := e.exhaust <= 0.0 and (e.running or e.stamina >= RUN_RESUME)
	e.running = e.run_input and wants_move and can_run and e.stamina > 0.0
	if e.running:
		e.rest = 0.0
		e.stamina -= (DRAIN_SEEKER if seeker else DRAIN_HIDER) * delta
		if e.stamina <= 0.0:
			e.stamina = 0.0
			e.running = false
			e.exhaust = EXHAUST_SEEKER if seeker else EXHAUST_HIDER
			if e.peer > 0:
				Net.send_to(e.peer, "cl_event", [{"type": "exhaust"}])
	else:
		e.rest += delta
		if e.rest > STAM_DELAY:
			e.stamina = minf(100.0, e.stamina + (REGEN_SEEKER if seeker else REGEN_HIDER) * delta)
	if e.exhaust > 0.0:
		return EXHAUST_SPEED_SEEKER if seeker else EXHAUST_SPEED_HIDER
	return (SEEK_RUN if seeker else RUN) if e.running else walk


## 경유점을 따라 가는 방향. 다 왔으면 ZERO
func _follow(e: Ent) -> Vector2:
	while not e.path.is_empty() and e.pos.distance_to(e.path[0]) < 3.0:
		e.path.pop_front()
	if e.path.is_empty():
		return Vector2.ZERO
	return (e.path[0] - e.pos).normalized()


## NPC와 봇 도망자: 명소·수풀·근처 아무 곳을 길찾기로 걸어가서 잠깐 멈춘다.
func _wander(e: Ent, delta: float) -> Vector2:
	if e.wait > 0.0:
		e.wait -= delta
		if e.wait <= 0.0:
			var roll := rng.randf()
			var dest: Vector2
			if roll < HOT_RATIO * 0.5:
				dest = MapData.random_hot_point(rng)
			elif roll < HOT_RATIO * 0.5 + BUSH_LOITER:
				dest = MapData.random_bush_near(rng, e.pos, 220.0)
			else:
				dest = MapData.random_point_near(rng, e.pos, 40.0, 220.0)
			e.path = MapData.find_path(e.pos, dest)
			e.target = dest
			e.move_run = 0.0
		return Vector2.ZERO
	var dir := _follow(e)
	if dir == Vector2.ZERO or e.move_run > 25.0:
		e.path.clear()
		# 수풀에 도착한 NPC는 조금 더 오래 머문다
		e.wait = rng.randf_range(1.5, 6.0) if MapData.is_bush(e.pos) else rng.randf_range(0.6, 4.0)
		return Vector2.ZERO
	if e.move_run > 1.0 and not e.moving:
		e.path.clear()
		e.wait = rng.randf_range(0.3, 1.5)
		return Vector2.ZERO
	return dir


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
	var s := _seeker()
	return s != null and can_see(s, e)


## 봇 술래: 보이는 수상한 행동(춤, 달리기, 쉬지 않고 걷기)을 기억했다가 쫓아가 쏜다.
func _bot_seeker(s: Ent, delta: float) -> Vector2:
	s.run_input = false
	if phase != Phase.PLAYING:
		return Vector2.ZERO
	for e: Ent in ents.values():
		if e == s or not e.alive or not can_see(s, e):
			continue
		var sus := float(s.suspicion.get(e.id, 0.0))
		s.seen_at[e.id] = e.pos
		if e.running:
			sus += delta * 1.2
		if e.emote != 0:
			sus += delta * 0.5
		sus = maxf(0.0, sus - delta * 0.03)
		if sus > 0.0:
			s.suspicion[e.id] = sus
	var best_id := 0
	var best := 0.9
	for id: int in s.suspicion.keys():
		if not ents.has(id) or not (ents[id] as Ent).alive:
			continue
		var t: Ent = ents[id]
		var score := float(s.suspicion[id]) - t.pos.distance_to(s.pos) / 400.0
		if score > best:
			best = score
			best_id = id
	if best_id != 0:
		var t: Ent = ents[best_id]
		var to := t.pos - s.pos
		if can_see(s, t):
			if to.length() < GUN_RANGE * 0.9:
				s.aim_input = to
				if absf(angle_difference(s.aim, to.angle())) < 0.12 and s.cooldown <= 0.0:
					_seeker_shoot(s, to + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6)))
				return Vector2.ZERO
			s.aim_input = Vector2.ZERO
			s.run_input = s.stamina > 40.0
			s.path.clear()
			return to.normalized()
		# 안 보이면 마지막으로 본 곳까지 길찾기 (지금 어디 있는지는 모른다)
		if s.path.is_empty():
			if not s.seen_at.has(best_id):
				s.suspicion.erase(best_id) # 본 적 없는 곳은 모른다
				return Vector2.ZERO
			var last: Vector2 = s.seen_at[best_id]
			if s.pos.distance_to(last) < 12.0:
				s.suspicion[best_id] = float(s.suspicion[best_id]) * 0.5 # 놓쳤다
			else:
				s.path = MapData.find_path(s.pos, last)
			if s.path.is_empty():
				s.suspicion[best_id] = float(s.suspicion[best_id]) * 0.5
	# 순찰 (또는 소리·추격 경로)
	if s.wait > 0.0:
		s.wait -= delta
		s.aim_input = Vector2.from_angle(s.aim + delta * 3.0)
		if s.wait <= 0.0:
			s.path = MapData.find_path(s.pos, MapData.random_point_near(rng, s.pos, 80.0, 300.0))
			s.aim_input = Vector2.ZERO
		return Vector2.ZERO
	var dir := _follow(s)
	if dir == Vector2.ZERO or s.move_run > 20.0 or (s.move_run > 1.0 and not s.moving):
		s.path.clear()
		s.wait = rng.randf_range(0.4, 1.2)
		return Vector2.ZERO
	return dir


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


## 각자에게 자기 시야에 보이는 사람만 보낸다. 잡힌 사람·관전자는 고른 사람(기본 술래) 시야로 본다.
## 보이지 않아도 들리는 것: 달리는 발소리(술래, 160px), 수풀 바스락(누구나, 시야 안)
func _send_snapshots() -> void:
	var seeker := _seeker()
	for p: int in players.keys():
		var me_e := _ent_of(p)
		var viewer: Ent = null
		if me_e != null and me_e.alive:
			viewer = me_e
		else:
			var sid: int = players[p].get("spec", 0)
			if sid > 0 and ents.has(sid) and (ents[sid] as Ent).alive:
				viewer = ents[sid]
			else:
				viewer = seeker
		var data := PackedInt32Array()
		var marks: Array = []
		for e: Ent in ents.values():
			if not e.alive:
				continue
			var hidden := viewer != null and not can_see(viewer, e)
			if viewer != null and viewer.kind == Kind.SEEKER and phase == Phase.HIDING and e != viewer:
				hidden = true # 숨는 시간: 술래는 눈을 감고 있다
			if hidden:
				if e.kind != Kind.NPC or MapData.is_bush(e.pos):
					var d := viewer.pos.distance_to(e.pos)
					if viewer.kind == Kind.SEEKER and e.kind == Kind.HIDER and e.running and d <= STEP_R and phase == Phase.PLAYING:
						if e.step_t <= 0.0:
							e.step_t = 0.5
							marks.append([e.pos.x + rng.randf_range(-20, 20), e.pos.y + rng.randf_range(-20, 20), 0])
					elif MapData.is_bush(e.pos) and e.moving and d <= vision_r(viewer) \
							and MapData.has_los(viewer.pos + Vector2(0, -6), e.pos + Vector2(0, -6)):
						marks.append([e.pos.x, e.pos.y, 1])
				continue
			var bits := 0
			if e.facing > 0:
				bits |= 1
			if e.moving:
				bits |= 2
			bits |= (e.emote & 15) << 2
			if e.running:
				bits |= 64
			if e.exhaust > 0.0:
				bits |= 128
			# 도망자 화면: 동료 도망자 표시
			if viewer != null and viewer.kind == Kind.HIDER and e.kind == Kind.HIDER and e != viewer:
				bits |= 256
			if MapData.is_bush(e.pos):
				bits |= 512
			data.append_array([e.id, int(round(e.pos.x * 4.0)), int(round(e.pos.y * 4.0)), bits])
		var me := {"phase": phase, "time": maxf(0.0, time_left), "hide": maxf(0.0, phase_t), "left": _hiders_left(),
			"aim": seeker.aim if seeker != null else 0.0, "final": final_sent,
			"view": viewer.id if viewer != null else 0, "vr": vision_r(viewer) if viewer != null else VR_HIDER,
			"marks": marks}
		if me_e != null:
			me["alive"] = me_e.alive
			me["gauge"] = me_e.gauge
			me["stun"] = maxf(0.0, me_e.stun)
			me["cool"] = maxf(0.0, me_e.cooldown)
			me["stam"] = me_e.stamina
			me["exh"] = me_e.exhaust > 0.0
			me["run"] = me_e.running
			# 심장 박동 단계: 술래가 300/190/110px 안 (벽 너머라도 느낀다)
			if me_e.kind == Kind.HIDER and seeker != null and me_e.alive:
				var d := me_e.pos.distance_to(seeker.pos)
				me["danger"] = 3 if d <= 110.0 else (2 if d <= 190.0 else (1 if d <= SOUND_R else 0))
		Net.send_to(p, "cl_snap", [data, me])
