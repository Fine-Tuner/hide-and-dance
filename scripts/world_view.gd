extends Node2D
class_name WorldView
## 클라이언트 화면: 격자 맵, 어몽어스식 시야(벽 그림자), 캐릭터, 이펙트, 소리 단서, HUD, 입력(PC·모바일).

signal back_to_menu

const JOY_R := 34.0 ## 조이스틱 반경 (화면 픽셀)
const TAP_SLOP := 14.0 ## 이보다 덜 움직이고 뗀 터치는 탭
const SOUND_R := 260.0
const DARK := Color(0.15, 0.14, 0.23) ## 시야 밖 밝기 (지도는 흐릿하게 보인다)

var font: Font
var ground: Sprite2D
var bushes: Sprite2D
var ysort: Node2D
var fx_layer: Node2D
var marks_layer: Node2D
var occluders: Node2D
var lamps: Node2D
var cam: Camera2D
var tint: CanvasModulate
var vision: PointLight2D
var props: Array[Node] = []
var chars := {} # id -> CharNode
var outfits := {} # id -> outfit
var my_id := 0
var role := "spectator"
var seeker_id := 0
var view_id := 0 ## 지금 시야의 주인 (나, 또는 관전 중인 사람)
var alive := true
var phase := 0
var gauge := 0.0
var stun := 0.0
var cool := 0.0
var stam := 100.0
var exh := false
var running := false
var danger := 0
var vr := 84.0
var final_on := false
var input_acc := 0.0
var last_dir := Vector2(99, 99)
var move_target := Vector2.INF
var gun: Node2D
var seeker_aim := 0.0
var shown_aim := 0.0
var mouse_t := -100.0
var marker: Node2D
var shake := 0.0
var marks: Array = [] ## [pos, kind, age]
var cues: Array = [] ## 흥 음악 방향 [pos, age]
var beat_t := 0.0
var run_held := false

# 터치
var is_touch := false
var joy_index := -1
var joy_center := Vector2.ZERO
var joy_vec := Vector2.ZERO
var tap_index := -1
var tap_pos := Vector2.ZERO
var joy_draw: Node2D
var wt := WebTouch.new() ## 웹 모바일: 브라우저 터치를 직접 받는다 (아이폰 대응)

# HUD
var hud: CanvasLayer
var lbl_time: Label
var lbl_role: Label
var lbl_left: Label
var lbl_hint: Label
var lbl_banner: Label
var gauge_bg: ColorRect
var gauge_fill: ColorRect
var gauge_lbl: Label
var stam_bg: ColorRect
var stam_fill: ColorRect
var blind: ColorRect
var blind_lbl: Label
var act_btn: Button
var run_btn: Button
var vignette: ColorRect
var cue_draw: Node2D
var banner_tween: Tween


func _ready() -> void:
	font = load("res://assets/fonts/Galmuri11.ttf")
	is_touch = DisplayServer.is_touchscreen_available() or OS.has_feature("web_android") or OS.has_feature("web_ios")
	tint = CanvasModulate.new()
	tint.color = DARK
	add_child(tint)
	ground = Sprite2D.new()
	ground.centered = false
	ground.z_index = -10
	add_child(ground)
	marks_layer = Node2D.new()
	marks_layer.z_index = -5
	marks_layer.draw.connect(_draw_marks)
	add_child(marks_layer)
	ysort = Node2D.new()
	ysort.y_sort_enabled = true
	add_child(ysort)
	bushes = Sprite2D.new()
	bushes.centered = false
	bushes.z_index = 15
	bushes.modulate.a = 0.93
	add_child(bushes)
	fx_layer = Node2D.new()
	fx_layer.z_index = 10
	add_child(fx_layer)
	occluders = Node2D.new()
	add_child(occluders)
	lamps = Node2D.new()
	add_child(lamps)
	vision = PointLight2D.new()
	vision.texture = MapArt.vision_light()
	vision.shadow_enabled = true
	vision.shadow_color = Color(0, 0, 0, 1)
	vision.energy = 1.15
	vision.color = Color(1.0, 0.97, 0.9)
	vision.blend_mode = Light2D.BLEND_MODE_ADD
	add_child(vision)
	marker = Node2D.new()
	marker.z_index = 1
	marker.visible = false
	marker.draw.connect(func() -> void:
		var c := Color(1, 1, 1, 0.7)
		marker.draw_rect(Rect2(-3, -1, 2, 2), c)
		marker.draw_rect(Rect2(1, -1, 2, 2), c)
		marker.draw_rect(Rect2(-1, -3, 2, 2), c)
		marker.draw_rect(Rect2(-1, 1, 2, 2), c))
	add_child(marker)
	gun = Node2D.new()
	gun.z_index = 20
	gun.visible = false
	gun.draw.connect(func() -> void:
		gun.draw_rect(Rect2(2, -1, 8, 3), Color8(30, 30, 40))
		gun.draw_rect(Rect2(3, -1, 6, 1), Color8(110, 110, 130))
		gun.draw_rect(Rect2(3, 2, 2, 2), Color8(30, 30, 40)))
	add_child(gun)
	cam = Camera2D.new()
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 7.0
	add_child(cam)
	_build_hud()
	wt.setup()
	if wt.ok and is_touch:
		# 버튼은 브라우저 터치로 직접 처리한다 (엔진 쪽 터치는 아이폰에서 불안정)
		act_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		run_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_viewport().size_changed.connect(_relayout)
	_relayout()
	Net.round_started.connect(_on_round_started)
	Net.snapshot_received.connect(_on_snapshot)
	Net.event_received.connect(_on_event)


# ------------------------------------------------------------ 맵

## 라운드마다 새 맵: 바닥 그림, 수풀 덮개, 소품, 벽 그림자 가림막, 가로등 빛
func _build_map() -> void:
	for n in props:
		n.queue_free()
	props.clear()
	for c in occluders.get_children():
		c.queue_free()
	for c in lamps.get_children():
		c.queue_free()
	ground.texture = MapArt.bake_ground()
	bushes.texture = MapArt.bake_bushes()
	var w := MapData.world
	# 맵 가장자리에서도 내 캐릭터가 조이스틱·버튼·게이지 밑에 깔리지 않게 (세로 화면 기준 여유)
	cam.limit_left = -140
	cam.limit_top = -160
	cam.limit_right = int(w.x) + 140
	cam.limit_bottom = int(w.y) + 320
	for o: Dictionary in MapData.obstacles():
		var kind: int = o["kind"]
		var tex := Art.prop(kind, int(o["seed"]))
		var s := Sprite2D.new()
		s.texture = tex
		s.centered = false
		s.offset = Vector2(-tex.get_width() / 2.0, -tex.get_height())
		var pos: Vector2 = o["pos"]
		s.position = pos.round()
		if kind == MapData.Kind.FLOWERS:
			s.scale = Vector2(0.3, 0.8)
		elif kind == MapData.Kind.STALL:
			s.scale = Vector2(0.45, 0.6)
		elif kind == MapData.Kind.BENCH:
			s.scale = Vector2(0.75, 1.0)
		ysort.add_child(s)
		props.append(s)
		if kind == MapData.Kind.LAMP:
			var l := PointLight2D.new()
			l.texture = MapArt.vision_light()
			l.texture_scale = 40.0 / 128.0
			l.energy = 0.32
			l.color = Color(1.0, 0.85, 0.55)
			l.position = pos + Vector2(0, -8)
			lamps.add_child(l)
	for r: Rect2 in MapArt.wall_rects():
		var occ := LightOccluder2D.new()
		var poly := OccluderPolygon2D.new()
		poly.polygon = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
		occ.occluder = poly
		occluders.add_child(occ)


# ------------------------------------------------------------ 네트워크 이벤트

func _on_round_started(info: Dictionary) -> void:
	MapData.set_seed(int(info.get("map_seed", 1)))
	_build_map()
	for n: CharNode in chars.values():
		n.queue_free()
	chars.clear()
	outfits.clear()
	marks.clear()
	cues.clear()
	for pair: Array in info["ents"]:
		outfits[int(pair[0])] = int(pair[1])
	my_id = int(info["my_id"])
	role = String(info["role"])
	seeker_id = int(info["seeker_id"])
	view_id = my_id if my_id != 0 else seeker_id
	alive = role != "spectator"
	gauge = 0.0
	cool = 0.0
	stun = 0.0
	stam = 100.0
	danger = 0
	final_on = false
	run_held = false
	lbl_role.text = "술래" if role == "seeker" else ("도망자" if role == "hider" else "관전 중")
	lbl_role.add_theme_color_override("font_color", Color8(255, 110, 110) if role == "seeker" else Color8(140, 230, 160))
	lbl_left.text = "남은 도망자 %d" % int(info["hiders"])
	lbl_time.add_theme_color_override("font_color", Color.WHITE)
	move_target = Vector2.INF
	act_btn.visible = role != "spectator"
	run_btn.visible = is_touch and role != "spectator"
	var mname := String(info.get("map_name", ""))
	if role == "seeker":
		lbl_hint.text = "왼쪽 드래그 이동 · 달리기 버튼 · 화면 탭하면 그쪽으로 발사 · NPC를 쏘면 기절!" if is_touch \
			else "WASD 이동 · Shift 달리기 · 클릭/[Space] 발사 · 음표 방향으로 가라 · NPC를 쏘면 기절!"
		_banner("%s · 당신은 술래! 음악 소리를 쫓아가 쏴라" % mname, Color8(255, 140, 120))
	elif role == "hider":
		lbl_hint.text = "왼쪽 드래그 이동 · 달리기는 NPC가 안 해요 · 술래가 안 보는 곳에서 흥 터뜨리기" if is_touch \
			else "WASD·클릭 이동 · Shift 달리기(NPC는 안 뜀) · 수풀에 숨기 · 흥 35%↑ [Space]"
		_banner("%s · 당신은 도망자! NPC인 척 숨어라" % mname, Color8(140, 230, 160))
	else:
		lbl_hint.text = "관전 중 · 화면을 누르면 다른 사람 시점으로"
	_update_act_btn()
	visible = true
	hud.visible = true
	_relayout()


func _on_snapshot(data: PackedInt32Array, me: Dictionary) -> void:
	phase = int(me["phase"])
	var present := {}
	var i := 0
	while i + 3 < data.size():
		var id := data[i]
		var pos := Vector2(data[i + 1], data[i + 2]) / 4.0
		var bits := data[i + 3]
		i += 4
		present[id] = true
		var n: CharNode = chars.get(id)
		if n == null:
			n = _spawn_char(id, pos)
		n.apply_state(pos, 1 if bits & 1 else -1, (bits & 2) != 0, (bits >> 2) & 15, (bits & 64) != 0, (bits & 128) != 0, (bits & 256) != 0)
	for id: int in chars.keys():
		if not present.has(id):
			var n: CharNode = chars[id]
			if n.visible:
				n.vanish()
	seeker_aim = float(me.get("aim", 0.0))
	view_id = int(me.get("view", view_id))
	vr = float(me.get("vr", vr))
	for m: Array in me.get("marks", []):
		marks.append([Vector2(float(m[0]), float(m[1])), int(m[2]), 0.0])
	var t := float(me["time"])
	lbl_time.text = "%02d:%02d" % [int(t) / 60, int(t) % 60]
	lbl_left.text = "남은 도망자 %d" % int(me["left"])
	if me.has("gauge"):
		gauge = float(me["gauge"])
		alive = bool(me["alive"])
		stun = float(me["stun"])
		cool = float(me.get("cool", 0.0))
		stam = float(me.get("stam", 100.0))
		exh = bool(me.get("exh", false))
		running = bool(me.get("run", false))
		danger = int(me.get("danger", 0))
	var hiding := phase == GameServer.Phase.HIDING
	blind.visible = hiding and role == "seeker"
	if blind.visible:
		blind_lbl.text = "도망자들이 숨는 중...\n%d" % ceili(float(me["hide"]))
	if hiding and role == "hider":
		lbl_time.text = "숨는 시간 %d" % ceili(float(me["hide"]))
	_update_gauge()
	_update_act_btn()


func _spawn_char(id: int, pos: Vector2) -> CharNode:
	var n := CharNode.new()
	var label := ""
	var col := Color.WHITE
	if id == seeker_id:
		label = "술래"
		col = Color8(255, 120, 120)
	if id == my_id and role == "hider":
		label = "▼ 나"
		col = Color8(140, 240, 170)
	elif id == my_id and role == "seeker":
		label = "▼ 술래(나)"
	n.setup(id, int(outfits.get(id, 0)), pos, label, font, col)
	ysort.add_child(n)
	chars[id] = n
	return n


func _view_pos() -> Vector2:
	var v: CharNode = chars.get(view_id)
	if v != null:
		return v.position
	return cam.get_screen_center_position()


func _on_event(ev: Dictionary) -> void:
	match String(ev.get("type", "")):
		"msg":
			_banner(String(ev["text"]), Color8(255, 230, 140))
		"go":
			_banner("술래가 눈을 떴다! 시작!", Color8(255, 255, 255))
			Sfx.play("go", 0.7)
		"final":
			final_on = true
			lbl_time.add_theme_color_override("font_color", Color8(255, 90, 90))
			_banner("통금 사이렌! 흥이 더 빨리 차오르고 술래 시야가 넓어진다", Color8(255, 110, 110))
			Sfx.play("alarm", 0.8)
			Input.vibrate_handheld(300)
		"push":
			_banner("12초 남음! 참을 수 없는 흥이 몰려온다", Color8(255, 170, 240))
		"exhaust":
			_banner("헉헉... 탈진! 잠깐 느려져요", Color8(170, 200, 255))
			Sfx.play("breath", 0.8)
		"music":
			var p := Vector2(float(ev["x"]), float(ev["y"]))
			var d := _view_pos().distance_to(p)
			if d <= SOUND_R:
				Sfx.play("music", 1.0 - d / SOUND_R * 0.75)
				# 안 보이는 곳이면 방향 표시
				if not bool(ev.get("seen", false)):
					cues.append([p, 0.0])
		"shot":
			var a := Vector2(float(ev["x0"]), float(ev["y0"]))
			_shot_fx(a, Vector2(float(ev["x1"]), float(ev["y1"])), String(ev["hit"]))
			var d2 := _view_pos().distance_to(a)
			Sfx.play("shot", clampf(1.0 - d2 / 500.0, 0.15, 1.0))
		"catch":
			var p := Vector2(float(ev["x"]), float(ev["y"]))
			_fx_at("cartoon-pow", p + Vector2(0, -12))
			_fx_at("poof", p)
			Sfx.play("hit", 0.9)
			_banner("명중! %s 탈락 (남은 %d)" % [String(ev["name"]), int(ev["left"])], Color8(255, 200, 90))
		"miss":
			var p2 := Vector2(float(ev["x"]), float(ev["y"]))
			_fx_at("collect-burst", p2)
			Sfx.play("stun", 0.8)
			_banner("헛방! NPC를 쐈다... 술래 %.1f초 기절!" % float(ev.get("dur", 2.0)), Color8(170, 200, 255))
			if role == "seeker":
				Input.vibrate_handheld(250)
		"caught":
			alive = false
			act_btn.visible = false
			run_btn.visible = false
			Input.vibrate_handheld(400)
			_banner("맞았다! 관전 중 · 화면을 누르면 다른 사람 시점", Color8(255, 120, 120))
			lbl_hint.text = "관전 중 · 화면을 누르면 다른 사람 시점으로"
		"end":
			var w := String(ev["winner"])
			_banner("술래 승리!" if w == "seeker" else "도망자 승리!", Color8(255, 240, 120))


func _fx_at(fx_name: String, p: Vector2) -> void:
	var fx := FxPlayer.make(fx_name)
	fx.position = p
	fx_layer.add_child(fx)


## 총알 궤적: 예광탄 + 총구 불꽃 + 맞은 자리 불티
func _shot_fx(from: Vector2, to: Vector2, hit: String) -> void:
	var a := from + Vector2(0, -11)
	var b := to + Vector2(0, -11)
	var fx := Node2D.new()
	fx.z_index = 35
	fx.draw.connect(func() -> void:
		var d := (b - a).normalized()
		fx.draw_line(a + d * 9.0, b, Color(1.0, 0.95, 0.6, 0.9), 1.0)
		fx.draw_circle(a + d * 10.0, 3.0, Color(1.0, 0.85, 0.3))
		fx.draw_circle(a + d * 10.0, 1.5, Color.WHITE)
		if hit == "none":
			for k in 5:
				var q := b + Vector2.from_angle(float(k) * 1.3) * 2.5
				fx.draw_rect(Rect2(q.round(), Vector2(1, 1)), Color(1.0, 0.8, 0.4)))
	add_child(fx)
	var tw := fx.create_tween()
	tw.tween_property(fx, "modulate:a", 0.0, 0.22)
	tw.tween_callback(fx.queue_free)
	if my_id == seeker_id:
		shake = 3.0
		Input.vibrate_handheld(35)


# ------------------------------------------------------------ 입력과 카메라

func _process(delta: float) -> void:
	if not visible:
		return
	var follow: CharNode = chars.get(view_id)
	if follow != null and follow.visible:
		cam.position = follow.position + Vector2(0, -10)
		vision.position = follow.position + Vector2(0, -6)
	vision.texture_scale = vr / 128.0 * 1.06
	vision.visible = hud.visible
	shake = maxf(0.0, shake - delta * 20.0)
	cam.offset = Vector2(randf_range(-shake, shake), randf_range(-shake, shake))
	shown_aim = lerp_angle(shown_aim, seeker_aim, 1.0 - exp(-14.0 * delta))
	var sk: CharNode = chars.get(seeker_id)
	if sk != null and sk.visible:
		gun.visible = true
		gun.position = sk.position + Vector2(0, -11)
		gun.rotation = shown_aim
		gun.scale.y = -1.0 if absf(wrapf(shown_aim, -PI, PI)) > PI / 2.0 else 1.0
		gun.queue_redraw()
	else:
		gun.visible = false
	# 소리 단서와 발자국은 잠깐 보였다 사라진다
	for m: Array in marks:
		m[2] = float(m[2]) + delta
	marks = marks.filter(func(m: Array) -> bool: return float(m[2]) < 1.4)
	for c: Array in cues:
		c[1] = float(c[1]) + delta
	cues = cues.filter(func(c: Array) -> bool: return float(c[1]) < 3.0)
	marks_layer.queue_redraw()
	cue_draw.queue_redraw()
	_heartbeat(delta)
	_poll_web_touch()
	# 조준: PC는 마우스
	var aim := Vector2.ZERO
	if role == "seeker" and not is_touch and chars.has(my_id) and Time.get_ticks_msec() / 1000.0 - mouse_t < 2.5:
		aim = get_global_mouse_position() - ((chars[my_id] as CharNode).position + Vector2(0, -10))
	# 이동: 키보드 > 조이스틱 > 탭한 곳
	var dir := Vector2.ZERO
	if alive and role != "spectator":
		dir = Input.get_vector("move_left", "move_right", "move_up", "move_down")
		if joy_index >= 0 and joy_vec.length() > 0.22:
			dir = joy_vec
		if dir != Vector2.ZERO:
			move_target = Vector2.INF
		elif move_target != Vector2.INF and chars.has(my_id):
			var to := move_target - (chars[my_id] as CharNode).target
			if to.length() < 3.0:
				move_target = Vector2.INF
			else:
				dir = to.normalized()
	else:
		move_target = Vector2.INF
	marker.visible = move_target != Vector2.INF
	if marker.visible:
		marker.position = move_target
	var run := (Input.is_action_pressed("run") or run_held) and alive
	input_acc += delta
	if input_acc >= 0.05 or (dir - last_dir).length() > 0.01:
		input_acc = 0.0
		last_dir = dir
		Net.send_input(dir, aim, run)
	joy_draw.queue_redraw()
	_update_stamina()


## 도망자: 술래가 가까우면 붉은 맥박 + 심장 소리 (260/170/90px 세 단계)
func _heartbeat(delta: float) -> void:
	var mat := vignette.material as ShaderMaterial
	if role != "hider" or not alive or danger <= 0 or phase != GameServer.Phase.PLAYING:
		mat.set_shader_parameter("amount", 0.0)
		beat_t = 0.0
		return
	var period: float = [1.2, 1.2, 0.75, 0.42][danger]
	beat_t += delta
	if beat_t >= period:
		beat_t = 0.0
		Sfx.play("heart", [0.0, 0.35, 0.6, 0.95][danger])
		if danger >= 3:
			Input.vibrate_handheld(40)
	var pulse := exp(-beat_t * 7.0)
	mat.set_shader_parameter("amount", [0.0, 0.18, 0.32, 0.5][danger] * (0.55 + 0.45 * pulse))


func _draw_marks() -> void:
	for m: Array in marks:
		var p: Vector2 = m[0]
		var a := 1.0 - float(m[2]) / 1.4
		if int(m[1]) == 0:
			# 달리는 발소리: 흙먼지 발자국
			marks_layer.draw_rect(Rect2(p + Vector2(-3, -1), Vector2(2, 2)), Color(0.85, 0.8, 0.65, a * 0.9))
			marks_layer.draw_rect(Rect2(p + Vector2(1, 1), Vector2(2, 2)), Color(0.85, 0.8, 0.65, a * 0.9))
			marks_layer.draw_arc(p, 6.0 + float(m[2]) * 6.0, 0.0, TAU, 12, Color(1, 1, 1, a * 0.4), 1.0)
		else:
			# 수풀 바스락: 흔들리는 잎
			for k in 3:
				var q := p + Vector2(-5 + k * 5, -10 - sin(float(m[2]) * 20.0 + k) * 2.0)
				marks_layer.draw_rect(Rect2(q, Vector2(2, 2)), Color(0.6, 1.0, 0.6, a))


## 흥 음악 방향 표시: 화면 가장자리 음표 + 거리 단계
func _draw_cues() -> void:
	var vs := get_viewport().get_visible_rect().size
	var center := vs * 0.5
	var xf := get_viewport().get_canvas_transform()
	for c: Array in cues:
		var wp: Vector2 = c[0]
		var sp := xf * wp
		var a := clampf(1.0 - float(c[1]) / 3.0, 0.0, 1.0)
		var d := _view_pos().distance_to(wp)
		var steps := 3 if d < 120.0 else (2 if d < 210.0 else 1)
		var on_screen := Rect2(Vector2(16, 40), vs - Vector2(32, 90)).has_point(sp)
		var pos := sp
		if not on_screen:
			var dir := (sp - center).normalized()
			var t := minf(absf((vs.x * 0.5 - 22) / maxf(0.001, absf(dir.x))), absf((vs.y * 0.5 - 46) / maxf(0.001, absf(dir.y))))
			pos = center + dir * t
		var col := Color(1.0, 0.55, 0.85, a)
		cue_draw.draw_circle(pos, 10.0, Color(0.1, 0.05, 0.15, a * 0.7))
		cue_draw.draw_string(font, pos + Vector2(-5, 5), "♪", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)
		for k in steps:
			var rr := 12.0 + k * 4.0 + fmod(float(c[1]) * 12.0, 4.0)
			cue_draw.draw_arc(pos, rr, -0.6, 0.6, 6, col, 1.0)
			cue_draw.draw_arc(pos, rr, PI - 0.6, PI + 0.6, 6, col, 1.0)


## 브라우저 터치 상태를 읽어 조이스틱·달리기·버튼·탭에 반영한다
func _poll_web_touch() -> void:
	if not wt.ok:
		return
	if not is_touch and wt.touch_count() > 0:
		is_touch = true
		act_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		run_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_relayout()
	var on := visible and hud.visible
	wt.set_enabled(on)
	if not on:
		return
	var vs := get_viewport().get_visible_rect().size
	var playing := alive and role != "spectator"
	var joy_zone := Rect2()
	if playing:
		joy_zone = Rect2(0, 0.5, 0.6, 0.5) if vs.y > vs.x else Rect2(0, 0.15, 0.45, 0.85)
	var act_r := Rect2()
	var run_r := Rect2()
	if act_btn.visible:
		var r := act_btn.get_global_rect().grow(6)
		act_r = Rect2(r.position / vs, r.size / vs)
	if run_btn.visible:
		var r2 := run_btn.get_global_rect().grow(6)
		run_r = Rect2(r2.position / vs, r2.size / vs)
	wt.set_zones(joy_zone, act_r, run_r)
	if wt.joy_active() and playing:
		var pts := wt.joy_points()
		joy_center = pts[0] * vs
		joy_vec = ((pts[1] - pts[0]) * vs / JOY_R).limit_length(1.0)
		joy_index = 0
	else:
		joy_index = -1
		joy_vec = Vector2.ZERO
	run_held = wt.run_held() and playing
	run_btn.modulate = Color(1.4, 1.4, 1.6) if run_held else Color.WHITE
	for _i in wt.take_acts():
		if playing:
			Net.send_action(0)
			act_btn.modulate = Color(1.5, 1.5, 1.5)
			create_tween().tween_property(act_btn, "modulate", Color.WHITE, 0.15)
	for p: Vector2 in wt.take_taps():
		_tap_world(p * vs, false)


func _screen_to_world(p: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * p


func _over_button(p: Vector2) -> bool:
	for b: Button in [act_btn, run_btn]:
		if b.visible and b.get_global_rect().grow(6).has_point(p):
			return true
	return false


## 화면 탭/클릭: 술래는 그쪽으로 발사, 도망자는 그쪽으로 이동, 관전자는 다음 사람 시점
func _tap_world(screen_pos: Vector2, move_only: bool) -> void:
	if not alive or role == "spectator":
		Net.send_spectate(-1)
		return
	var wp := _screen_to_world(screen_pos)
	if role == "seeker" and not move_only and chars.has(my_id):
		# 총은 몸 높이(발 위 10px)에서 나간다
		Net.send_action(0, wp - ((chars[my_id] as CharNode).position + Vector2(0, -10)))
	else:
		move_target = MapData.resolve(wp)


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not hud.visible:
		return
	if wt.ok and (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return # 웹에서는 브라우저 터치를 직접 받는다 (_poll_web_touch)
	if event is InputEventScreenTouch:
		if not is_touch:
			is_touch = true
			_relayout()
		var st := event as InputEventScreenTouch
		if st.pressed:
			if _over_button(st.position):
				return
			if alive and role != "spectator" and joy_index < 0 and _is_joy_zone(st.position):
				joy_index = st.index
				joy_center = st.position
				joy_vec = Vector2.ZERO
			elif tap_index < 0:
				tap_index = st.index
				tap_pos = st.position
		else:
			if st.index == joy_index:
				joy_index = -1
				joy_vec = Vector2.ZERO
			elif st.index == tap_index:
				tap_index = -1
				if st.position.distance_to(tap_pos) < TAP_SLOP:
					_tap_world(st.position, false)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == joy_index:
			joy_vec = ((sd.position - joy_center) / JOY_R).limit_length(1.0)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouse and (event as InputEventMouse).device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseMotion:
		mouse_t = Time.get_ticks_msec() / 1000.0
		return
	if event.is_action_pressed("action") and alive and role != "spectator":
		Net.send_action(0)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_tap_world(mb.position, false)
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_tap_world(mb.position, true)


func _draw_joy() -> void:
	if not is_touch or not hud.visible or not alive or role == "spectator":
		return
	var vs := get_viewport().get_visible_rect().size
	var c := joy_center if joy_index >= 0 else Vector2(70, vs.y - (130.0 if vs.y > vs.x else 80.0))
	var a := 0.55 if joy_index >= 0 else 0.25
	joy_draw.draw_circle(c, JOY_R, Color(1, 1, 1, a * 0.25))
	joy_draw.draw_arc(c, JOY_R, 0.0, TAU, 32, Color(1, 1, 1, a), 1.5)
	joy_draw.draw_circle(c + joy_vec * JOY_R, 12.0, Color(1, 1, 1, a))


# ------------------------------------------------------------ HUD

func _mk_label(size_px: int, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_outline_color", Color8(20, 16, 28))
	l.add_theme_constant_override("outline_size", 4)
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _bar(bg_col: Color, fill_col: Color) -> Array:
	var bg := ColorRect.new()
	bg.color = bg_col
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(bg)
	var fill := ColorRect.new()
	fill.color = fill_col
	fill.position = Vector2(2, 2)
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(fill)
	return [bg, fill]


func _build_hud() -> void:
	hud = CanvasLayer.new()
	hud.layer = 5
	add_child(hud)
	vignette = ColorRect.new()
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform float amount = 0.0;
void fragment() {
	vec2 d = (UV - 0.5) * 2.0;
	float e = smoothstep(0.55, 1.35, length(d));
	COLOR = vec4(0.85, 0.05, 0.1, e * amount);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	vignette.material = mat
	hud.add_child(vignette)
	blind = ColorRect.new()
	blind.color = Color(0.03, 0.02, 0.08, 0.96)
	blind.set_anchors_preset(Control.PRESET_FULL_RECT)
	blind.mouse_filter = Control.MOUSE_FILTER_IGNORE
	blind.visible = false
	hud.add_child(blind)
	blind_lbl = _mk_label(22, HORIZONTAL_ALIGNMENT_CENTER)
	blind_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	blind_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	blind.add_child(blind_lbl)
	cue_draw = Node2D.new()
	cue_draw.draw.connect(_draw_cues)
	hud.add_child(cue_draw)

	lbl_time = _mk_label(22, HORIZONTAL_ALIGNMENT_CENTER)
	lbl_time.set_anchors_preset(Control.PRESET_CENTER_TOP)
	lbl_time.position = Vector2(-100, 4)
	lbl_time.size = Vector2(200, 26)
	hud.add_child(lbl_time)
	lbl_role = _mk_label(11, HORIZONTAL_ALIGNMENT_LEFT)
	lbl_role.position = Vector2(8, 6)
	hud.add_child(lbl_role)
	lbl_left = _mk_label(11, HORIZONTAL_ALIGNMENT_RIGHT)
	lbl_left.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	lbl_left.position = Vector2(-158, 6)
	lbl_left.size = Vector2(150, 14)
	hud.add_child(lbl_left)
	lbl_hint = _mk_label(11, HORIZONTAL_ALIGNMENT_CENTER)
	lbl_hint.add_theme_color_override("font_color", Color8(200, 200, 220))
	hud.add_child(lbl_hint)
	lbl_banner = _mk_label(11, HORIZONTAL_ALIGNMENT_CENTER)
	lbl_banner.modulate.a = 0.0
	hud.add_child(lbl_banner)

	var g := _bar(Color8(20, 16, 28), Color8(255, 120, 200))
	gauge_bg = g[0]
	gauge_fill = g[1]
	gauge_lbl = _mk_label(11, HORIZONTAL_ALIGNMENT_CENTER)
	gauge_lbl.position = Vector2(-18, -16)
	gauge_lbl.size = Vector2(200, 14)
	gauge_bg.add_child(gauge_lbl)
	var st := _bar(Color8(20, 16, 28), Color8(120, 220, 255))
	stam_bg = st[0]
	stam_fill = st[1]

	act_btn = Button.new()
	act_btn.focus_mode = Control.FOCUS_NONE
	act_btn.pressed.connect(func() -> void:
		if alive and role != "spectator":
			Net.send_action(0))
	hud.add_child(act_btn)
	run_btn = Button.new()
	run_btn.text = "달리기"
	run_btn.focus_mode = Control.FOCUS_NONE
	run_btn.visible = false
	run_btn.button_down.connect(func() -> void: run_held = true)
	run_btn.button_up.connect(func() -> void: run_held = false)
	hud.add_child(run_btn)

	joy_draw = Node2D.new()
	joy_draw.draw.connect(_draw_joy)
	hud.add_child(joy_draw)
	hud.visible = false


## 화면 크기(가로/세로)에 맞춰 HUD를 다시 배치한다
func _relayout() -> void:
	if hud == null:
		return
	var vs := get_viewport().get_visible_rect().size
	var portrait := vs.y > vs.x
	var w := vs.x - 16.0
	_place(lbl_hint, Control.PRESET_CENTER_BOTTOM, Vector2(-w / 2.0, -36.0 if portrait else -18.0), Vector2(w, 30.0 if portrait else 14.0))
	_place(lbl_banner, Control.PRESET_CENTER_TOP, Vector2(-w / 2.0, 34.0), Vector2(w, 30.0))
	for l: Label in [lbl_hint, lbl_banner]:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var gy := -150.0 if portrait else -50.0
	_place(gauge_bg, Control.PRESET_CENTER_BOTTOM, Vector2(-82, gy), Vector2(164, 12))
	_place(stam_bg, Control.PRESET_CENTER_BOTTOM, Vector2(-82, gy + 16.0), Vector2(164, 7))
	var bs := Vector2(104, 28)
	var lift := 28.0
	if is_touch:
		bs = Vector2(104, 52) if portrait else Vector2(100, 44)
		lift = 56.0 if portrait else 26.0
	_place(act_btn, Control.PRESET_BOTTOM_RIGHT, Vector2(-bs.x - 10.0, -bs.y - lift), bs)
	var run_pos := Vector2(-bs.x * 2.0 - 18.0, -bs.y - lift)
	_place(run_btn, Control.PRESET_BOTTOM_RIGHT, run_pos, bs)
	for b: Button in [act_btn, run_btn]:
		b.add_theme_font_size_override("font_size", 16 if is_touch else 11)


## 앵커 기준 위치·크기로 놓는다 (position은 트리 안에서 절대 좌표라 쓰지 않는다)
func _place(c: Control, preset: int, pos: Vector2, size_v: Vector2) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = pos.x
	c.offset_top = pos.y
	c.offset_right = pos.x + size_v.x
	c.offset_bottom = pos.y + size_v.y


func _is_joy_zone(p: Vector2) -> bool:
	var vs := get_viewport().get_visible_rect().size
	if vs.y > vs.x:
		return p.x < vs.x * 0.55 and p.y > vs.y * 0.55
	return p.x < vs.x * 0.42


func _update_act_btn() -> void:
	if role == "seeker":
		if stun > 0.0:
			act_btn.text = "기절!"
			act_btn.disabled = true
		elif cool > 0.05:
			act_btn.text = "장전 중"
			act_btn.disabled = true
		else:
			act_btn.text = "발사!"
			act_btn.disabled = phase != GameServer.Phase.PLAYING
	elif role == "hider":
		act_btn.text = "흥 터뜨리기"
		act_btn.disabled = gauge < GameServer.EARLY_MIN or phase != GameServer.Phase.PLAYING


func _update_gauge() -> void:
	if role != "hider":
		gauge_bg.visible = false
		return
	gauge_bg.visible = alive
	var g := clampf(gauge, 0.0, 100.0)
	gauge_fill.size = Vector2(160.0 * g / 100.0, 8)
	var hot := g >= 80.0
	gauge_fill.color = Color8(255, 80, 120) if hot and int(Time.get_ticks_msec() / 120) % 2 == 0 else Color8(255, 140, 210)
	if phase == GameServer.Phase.HIDING:
		gauge_lbl.text = "흥 게이지 (시작 후 차오름)"
	elif g >= GameServer.EARLY_MIN and not is_touch:
		gauge_lbl.text = "흥 게이지 %d%%  [Space] 터뜨리기" % int(g)
	else:
		gauge_lbl.text = "흥 게이지 %d%%" % int(g)


func _update_stamina() -> void:
	stam_bg.visible = alive and role != "spectator" and hud.visible
	stam_fill.size = Vector2(160.0 * clampf(stam, 0.0, 100.0) / 100.0, 3)
	if exh:
		stam_fill.color = Color8(255, 90, 90) if int(Time.get_ticks_msec() / 150) % 2 == 0 else Color8(140, 60, 60)
	elif stam < GameServer.RUN_RESUME:
		stam_fill.color = Color8(230, 180, 90)
	else:
		stam_fill.color = Color8(120, 220, 255) if not running else Color8(170, 240, 255)
	run_btn.text = "헉헉..." if exh else "달리기"


func _banner(text: String, col: Color) -> void:
	lbl_banner.text = text
	lbl_banner.add_theme_color_override("font_color", col)
	if banner_tween != null:
		banner_tween.kill()
	lbl_banner.modulate.a = 1.0
	banner_tween = create_tween()
	banner_tween.tween_interval(2.4)
	banner_tween.tween_property(lbl_banner, "modulate:a", 0.0, 0.6)


func clear_world() -> void:
	for n: CharNode in chars.values():
		n.queue_free()
	chars.clear()
	for c in fx_layer.get_children():
		c.queue_free()
	marks.clear()
	cues.clear()
	hud.visible = false
	gun.visible = false
	vision.visible = false
	joy_index = -1
	tap_index = -1
	joy_vec = Vector2.ZERO
	run_held = false
	(vignette.material as ShaderMaterial).set_shader_parameter("amount", 0.0)
