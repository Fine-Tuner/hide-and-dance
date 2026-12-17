extends Node2D
class_name WorldView
## 클라이언트 화면: 맵, 캐릭터, 이펙트, 카메라, HUD, 입력(PC·모바일).

signal back_to_menu

const JOY_R := 34.0 ## 조이스틱 반경 (화면 픽셀)
const TAP_SLOP := 14.0 ## 이보다 덜 움직이고 뗀 터치는 탭

var font: Font
var ground: Node2D
var ysort: Node2D
var fx_layer: Node2D
var cam: Camera2D
var props: Array[Node] = []
var chars := {} # id -> CharNode
var outfits := {} # id -> outfit
var my_id := 0
var role := "spectator"
var seeker_id := 0
var alive := true
var phase := 0
var gauge := 0.0
var stun := 0.0
var cool := 0.0
var input_acc := 0.0
var last_dir := Vector2(99, 99)
var move_target := Vector2.INF
var night: ColorRect # 술래 화면의 어둠
var cone: Node2D # 다른 사람에게 보이는 술래 손전등
var gun: Node2D # 술래 손의 총
var seeker_aim := 0.0
var shown_aim := 0.0
var mouse_t := -100.0
var marker: Node2D
var shake := 0.0

# 터치
var is_touch := false
var joy_index := -1
var joy_center := Vector2.ZERO
var joy_vec := Vector2.ZERO
var tap_index := -1
var tap_pos := Vector2.ZERO
var joy_draw: Node2D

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
var blind: ColorRect
var blind_lbl: Label
var act_btn: Button
var banner_tween: Tween


func _ready() -> void:
	font = load("res://assets/fonts/Galmuri11.ttf")
	is_touch = DisplayServer.is_touchscreen_available() or OS.has_feature("web_android") or OS.has_feature("web_ios")
	var tint := CanvasModulate.new()
	tint.color = Color(0.82, 0.84, 1.0)
	add_child(tint)
	ground = Node2D.new()
	ground.draw.connect(_draw_ground)
	add_child(ground)
	ysort = Node2D.new()
	ysort.y_sort_enabled = true
	add_child(ysort)
	fx_layer = Node2D.new()
	fx_layer.z_index = 10
	add_child(fx_layer)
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
	night = ColorRect.new()
	night.size = MapData.WORLD
	night.material = NightFx.dark_material()
	night.mouse_filter = Control.MOUSE_FILTER_IGNORE
	night.z_index = 30
	night.visible = false
	add_child(night)
	cone = Node2D.new()
	cone.z_index = 25
	cone.visible = false
	cone.draw.connect(_draw_cone)
	add_child(cone)
	gun = Node2D.new()
	gun.z_index = 32
	gun.visible = false
	gun.draw.connect(func() -> void:
		gun.draw_rect(Rect2(2, -1, 8, 3), Color8(30, 30, 40))
		gun.draw_rect(Rect2(3, -1, 6, 1), Color8(110, 110, 130))
		gun.draw_rect(Rect2(3, 2, 2, 2), Color8(30, 30, 40)))
	add_child(gun)
	cam = Camera2D.new()
	# 맵 가장자리에서도 내 캐릭터가 조이스틱·버튼 밑에 깔리지 않게 카메라가 바깥으로 조금 나갈 수 있다
	cam.limit_left = -90
	cam.limit_top = -70
	cam.limit_right = int(MapData.WORLD.x) + 90
	cam.limit_bottom = int(MapData.WORLD.y) + 150
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 6.0
	cam.position = MapData.WORLD * 0.5
	add_child(cam)
	_build_hud()
	get_viewport().size_changed.connect(_relayout)
	_relayout()
	Net.round_started.connect(_on_round_started)
	Net.snapshot_received.connect(_on_snapshot)
	Net.event_received.connect(_on_event)


# ------------------------------------------------------------ 맵

func _draw_ground() -> void:
	# 맵 바깥: 어두운 수풀 + 울타리
	ground.draw_rect(Rect2(Vector2(-300, -300), MapData.WORLD + Vector2(600, 600)), Color8(14, 26, 22))
	ground.draw_texture_rect(Art.grass_tile(), Rect2(Vector2.ZERO, MapData.WORLD), true)
	var fence := Color8(92, 64, 44)
	ground.draw_rect(Rect2(Vector2(-4, -4), MapData.WORLD + Vector2(8, 8)), fence, false, 3.0)
	for x in range(0, int(MapData.WORLD.x) + 1, 24):
		ground.draw_rect(Rect2(x - 1, -9, 3, 10), fence)
		ground.draw_rect(Rect2(x - 1, MapData.WORLD.y - 1, 3, 10), fence)
	for y in range(0, int(MapData.WORLD.y) + 1, 24):
		ground.draw_rect(Rect2(-9, y - 1, 10, 3), fence)
		ground.draw_rect(Rect2(MapData.WORLD.x - 1, y - 1, 10, 3), fence)
	var stone := Art.stone_tile()
	for p: Rect2 in MapData.paths():
		ground.draw_texture_rect(stone, p, true)
	# 광장: 돌 타일 원형(16px 격자)
	var r := MapData.plaza_r
	var c := MapData.center
	for y in range(int(c.y - r), int(c.y + r), 16):
		for x in range(int(c.x - r), int(c.x + r), 16):
			if Vector2(x + 8, y + 8).distance_to(c) < r:
				ground.draw_texture(stone, Vector2(x, y))
	for i in 96:
		var a := TAU * float(i) / 96.0
		var p := c + Vector2(cos(a), sin(a)) * r
		ground.draw_rect(Rect2(p.floor() - Vector2(2, 2), Vector2(4, 4)), Color8(66, 62, 80))


## 라운드마다 새 맵으로 다시 깐다
func _build_map() -> void:
	for n in props:
		n.queue_free()
	props.clear()
	ground.queue_redraw()
	NightFx.refresh_lights()
	for o: Dictionary in MapData.obstacles():
		var kind: int = o["kind"]
		var tex := Art.prop(kind, int(o["seed"]))
		var s := Sprite2D.new()
		s.texture = tex
		s.centered = false
		s.offset = Vector2(-tex.get_width() / 2.0, -tex.get_height())
		var pos: Vector2 = o["pos"]
		if kind == MapData.Kind.FLOWERS:
			s.offset.y += 2
		s.position = pos.round()
		ysort.add_child(s)
		props.append(s)
		if kind == MapData.Kind.LAMP or kind == MapData.Kind.STALL:
			var glow := Sprite2D.new()
			glow.texture = Art.light_blob()
			var mat := CanvasItemMaterial.new()
			mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			glow.material = mat
			glow.position = pos + Vector2(0, -28 if kind == MapData.Kind.LAMP else -16)
			glow.scale = Vector2(1.6, 1.6) if kind == MapData.Kind.LAMP else Vector2(1.2, 1.0)
			glow.z_index = 5
			add_child(glow)
			props.append(glow)


# ------------------------------------------------------------ 네트워크 이벤트

func _on_round_started(info: Dictionary) -> void:
	MapData.set_seed(int(info.get("map_seed", 1)))
	_build_map()
	for n: CharNode in chars.values():
		n.queue_free()
	chars.clear()
	outfits.clear()
	for pair: Array in info["ents"]:
		outfits[int(pair[0])] = int(pair[1])
	my_id = int(info["my_id"])
	role = String(info["role"])
	seeker_id = int(info["seeker_id"])
	alive = role != "spectator"
	gauge = 0.0
	cool = 0.0
	stun = 0.0
	lbl_role.text = "술래" if role == "seeker" else ("도망자" if role == "hider" else "관전 중")
	lbl_role.add_theme_color_override("font_color", Color8(255, 110, 110) if role == "seeker" else Color8(140, 230, 160))
	lbl_left.text = "남은 도망자 %d" % int(info["hiders"])
	gauge_bg.visible = role == "hider"
	move_target = Vector2.INF
	act_btn.visible = role != "spectator"
	if role == "seeker":
		lbl_hint.text = "왼쪽 드래그 이동 · 화면 탭하면 그쪽으로 발사 · NPC를 쏘면 기절!" if is_touch \
			else "WASD 이동 · 마우스 손전등 · 클릭/[Space] 발사 · 우클릭 이동 · NPC를 쏘면 기절!"
		_banner("당신은 술래! 춤추는 수상한 놈을 쏴라", Color8(255, 140, 120))
	elif role == "hider":
		lbl_hint.text = "왼쪽 드래그·탭으로 이동 · 손전등 밖 어둠에서 흥 터뜨리기" if is_touch \
			else "WASD·클릭 이동 · 손전등 밖 어둠에서 터뜨리면 안전 · 흥 35%↑ [Space]"
		_banner("당신은 도망자! 군중 속 NPC인 척 하세요", Color8(140, 230, 160))
	else:
		lbl_hint.text = "이번 라운드는 관전 중이에요"
	night.visible = role == "seeker"
	cone.visible = role != "seeker"
	_update_act_btn()
	visible = true
	hud.visible = true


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
		n.apply_state(pos, 1 if bits & 1 else -1, (bits & 2) != 0, (bits >> 2) & 15, (bits & 64) != 0, (bits & 128) != 0)
	for id: int in chars.keys():
		if not present.has(id):
			var n: CharNode = chars[id]
			if n.visible:
				n.vanish()
	seeker_aim = float(me.get("aim", 0.0))
	var t := float(me["time"])
	lbl_time.text = "%02d:%02d" % [int(t) / 60, int(t) % 60]
	lbl_left.text = "남은 도망자 %d" % int(me["left"])
	if me.has("gauge"):
		gauge = float(me["gauge"])
		alive = bool(me["alive"])
		stun = float(me["stun"])
		cool = float(me.get("cool", 0.0))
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


func _on_event(ev: Dictionary) -> void:
	match String(ev.get("type", "")):
		"msg":
			_banner(String(ev["text"]), Color8(255, 230, 140))
		"go":
			_banner("술래가 눈을 떴다! 시작!", Color8(255, 255, 255))
		"shot":
			_shot_fx(Vector2(float(ev["x0"]), float(ev["y0"])), Vector2(float(ev["x1"]), float(ev["y1"])), String(ev["hit"]))
		"catch":
			var p := Vector2(float(ev["x"]), float(ev["y"]))
			_fx_at("cartoon-pow", p + Vector2(0, -12))
			_fx_at("poof", p)
			_banner("명중! %s 탈락 (남은 %d)" % [String(ev["name"]), int(ev["left"])], Color8(255, 200, 90))
		"miss":
			var p2 := Vector2(float(ev["x"]), float(ev["y"]))
			_fx_at("collect-burst", p2)
			_banner("헛방! NPC를 쐈다... 술래 기절!", Color8(170, 200, 255))
			if role == "seeker":
				Input.vibrate_handheld(250)
		"caught":
			alive = false
			act_btn.visible = false
			Input.vibrate_handheld(400)
			_banner("맞았다! 이제 술래를 관전합니다", Color8(255, 120, 120))
		"end":
			var w := String(ev["winner"])
			_banner("술래 승리!" if w == "seeker" else "도망자 승리!", Color8(255, 240, 120))


func _fx_at(fx_name: String, p: Vector2) -> void:
	var fx := FxPlayer.make(fx_name)
	fx.position = p
	fx_layer.add_child(fx)


## 총알 궤적: 노란 예광탄 + 총구 불꽃 + 맞은 자리 불티. 어둠 위에 그려서 누구에게나 보인다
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
	if chars.has(my_id) and my_id == seeker_id:
		shake = 3.0
		Input.vibrate_handheld(35)


# ------------------------------------------------------------ 입력과 카메라

func _process(delta: float) -> void:
	if not visible:
		return
	var follow: CharNode = null
	if alive and chars.has(my_id):
		follow = chars[my_id]
	elif chars.has(seeker_id):
		follow = chars[seeker_id]
	if follow != null and follow.visible:
		cam.position = follow.position + Vector2(0, -10)
	shake = maxf(0.0, shake - delta * 20.0)
	cam.offset = Vector2(randf_range(-shake, shake), randf_range(-shake, shake))
	shown_aim = lerp_angle(shown_aim, seeker_aim, 1.0 - exp(-14.0 * delta))
	var sk: CharNode = chars.get(seeker_id)
	if sk != null:
		var mat := night.material as ShaderMaterial
		mat.set_shader_parameter("seeker_pos", sk.position)
		mat.set_shader_parameter("aim", shown_aim)
		cone.position = sk.position
		cone.rotation = shown_aim
		cone.queue_redraw()
		gun.visible = sk.visible and not sk.dark
		gun.position = sk.position + Vector2(0, -11)
		gun.rotation = shown_aim
		gun.scale.y = -1.0 if absf(wrapf(shown_aim, -PI, PI)) > PI / 2.0 else 1.0
		gun.queue_redraw()
	else:
		gun.visible = false
	# 조준: PC는 마우스
	var aim := Vector2.ZERO
	if role == "seeker" and not is_touch and chars.has(my_id) and Time.get_ticks_msec() / 1000.0 - mouse_t < 2.5:
		aim = get_global_mouse_position() - (chars[my_id] as CharNode).position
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
	input_acc += delta
	if input_acc >= 0.05 or (dir - last_dir).length() > 0.01:
		input_acc = 0.0
		last_dir = dir
		Net.send_input(dir, aim)
	joy_draw.queue_redraw()


func _screen_to_world(p: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * p


func _over_button(p: Vector2) -> bool:
	return act_btn.visible and act_btn.get_global_rect().grow(6).has_point(p)


## 화면 탭/클릭: 술래는 그쪽으로 발사, 도망자는 그쪽으로 이동
func _tap_world(screen_pos: Vector2, move_only: bool) -> void:
	var wp := _screen_to_world(screen_pos)
	if role == "seeker" and not move_only and chars.has(my_id):
		Net.send_action(0, wp - (chars[my_id] as CharNode).position)
	else:
		move_target = MapData.resolve(wp)


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not alive or role == "spectator":
		return
	# 터치
	if event is InputEventScreenTouch:
		if not is_touch:
			is_touch = true
			_relayout()
		var st := event as InputEventScreenTouch
		if st.pressed:
			if _over_button(st.position):
				return
			if joy_index < 0 and _is_joy_zone(st.position):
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
			var v := (sd.position - joy_center) / JOY_R
			joy_vec = v.limit_length(1.0)
		get_viewport().set_input_as_handled()
		return
	# 마우스 (터치에서 흉내 낸 마우스 이벤트는 무시)
	if event is InputEventMouse and (event as InputEventMouse).device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseMotion:
		mouse_t = Time.get_ticks_msec() / 1000.0
		return
	if event.is_action_pressed("action"):
		Net.send_action(0)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_tap_world(mb.position, false)
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_tap_world(mb.position, true)


func _draw_cone() -> void:
	# 도망자 화면: 술래 손전등이 비추는 곳을 은은하게 표시
	var pts := PackedVector2Array([Vector2.ZERO])
	var n := 14
	for i in n + 1:
		var a := -MapData.CONE_HALF + 2.0 * MapData.CONE_HALF * float(i) / float(n)
		pts.append(Vector2.from_angle(a) * MapData.CONE_RANGE)
	cone.draw_colored_polygon(pts, Color(1.0, 0.9, 0.5, 0.13))
	cone.draw_polyline(pts + PackedVector2Array([Vector2.ZERO]), Color(1.0, 0.9, 0.5, 0.35), 1.0)


func _draw_joy() -> void:
	if not is_touch or not hud.visible or not alive or role == "spectator":
		return
	var vs := get_viewport().get_visible_rect().size
	var c := joy_center if joy_index >= 0 else Vector2(64, vs.y - (110.0 if vs.y > vs.x else 70.0))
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


func _build_hud() -> void:
	hud = CanvasLayer.new()
	hud.layer = 5
	add_child(hud)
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
	lbl_hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	lbl_hint.position = Vector2(-320, -18)
	lbl_hint.size = Vector2(640, 14)
	lbl_hint.add_theme_color_override("font_color", Color8(200, 200, 220))
	hud.add_child(lbl_hint)
	lbl_banner = _mk_label(11, HORIZONTAL_ALIGNMENT_CENTER)
	lbl_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	lbl_banner.position = Vector2(-320, 34)
	lbl_banner.size = Vector2(640, 16)
	lbl_banner.modulate.a = 0.0
	hud.add_child(lbl_banner)

	gauge_bg = ColorRect.new()
	gauge_bg.color = Color8(20, 16, 28)
	gauge_bg.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	gauge_bg.position = Vector2(-82, -46)
	gauge_bg.size = Vector2(164, 12)
	gauge_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(gauge_bg)
	gauge_fill = ColorRect.new()
	gauge_fill.color = Color8(255, 120, 200)
	gauge_fill.position = Vector2(2, 2)
	gauge_fill.size = Vector2(0, 8)
	gauge_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gauge_bg.add_child(gauge_fill)
	gauge_lbl = _mk_label(11, HORIZONTAL_ALIGNMENT_CENTER)
	gauge_lbl.position = Vector2(-18, -16)
	gauge_lbl.size = Vector2(200, 14)
	gauge_bg.add_child(gauge_lbl)

	act_btn = Button.new()
	act_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	var big := is_touch
	act_btn.size = Vector2(112, 44) if big else Vector2(104, 28)
	act_btn.position = Vector2(-act_btn.size.x - 10, -act_btn.size.y - 28)
	act_btn.focus_mode = Control.FOCUS_NONE
	act_btn.add_theme_font_size_override("font_size", 16 if big else 11)
	act_btn.pressed.connect(func() -> void:
		if alive and role != "spectator":
			Net.send_action(0))
	hud.add_child(act_btn)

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
	# 세로 화면: 게이지는 조이스틱·버튼 위로 올린다
	_place(gauge_bg, Control.PRESET_CENTER_BOTTOM, Vector2(-82, -150.0 if portrait else -46.0), Vector2(164, 12))
	var bs := Vector2(104, 28)
	var lift := 28.0
	if is_touch:
		bs = Vector2(116, 52) if portrait else Vector2(112, 44)
		lift = 56.0 if portrait else 26.0
	_place(act_btn, Control.PRESET_BOTTOM_RIGHT, Vector2(-bs.x - 10.0, -bs.y - lift), bs)
	act_btn.add_theme_font_size_override("font_size", 16 if is_touch else 11)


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
	gauge_fill.size.x = 160.0 * g / 100.0
	var hot := g >= 80.0
	gauge_fill.color = Color8(255, 80, 120) if hot and int(Time.get_ticks_msec() / 120) % 2 == 0 else Color8(255, 140, 210)
	if phase == GameServer.Phase.HIDING:
		gauge_lbl.text = "흥 게이지 (시작 후 차오름)"
	elif g >= GameServer.EARLY_MIN and not is_touch:
		gauge_lbl.text = "흥 게이지 %d%%  [Space] 터뜨리기" % int(g)
	else:
		gauge_lbl.text = "흥 게이지 %d%%" % int(g)


func _banner(text: String, col: Color) -> void:
	lbl_banner.text = text
	lbl_banner.add_theme_color_override("font_color", col)
	if banner_tween != null:
		banner_tween.kill()
	lbl_banner.modulate.a = 1.0
	banner_tween = create_tween()
	banner_tween.tween_interval(2.2)
	banner_tween.tween_property(lbl_banner, "modulate:a", 0.0, 0.6)


func clear_world() -> void:
	for n: CharNode in chars.values():
		n.queue_free()
	chars.clear()
	for c in fx_layer.get_children():
		c.queue_free()
	hud.visible = false
	night.visible = false
	cone.visible = false
	gun.visible = false
	joy_index = -1
	tap_index = -1
	joy_vec = Vector2.ZERO
