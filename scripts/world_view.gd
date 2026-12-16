extends Node2D
class_name WorldView
## 클라이언트 화면: 맵, 캐릭터, 이펙트, 카메라, HUD, 입력.

signal back_to_menu

var font: Font
var ysort: Node2D
var fx_layer: Node2D
var cam: Camera2D
var chars := {} # id -> CharNode
var outfits := {} # id -> outfit
var my_id := 0
var role := "spectator"
var seeker_id := 0
var alive := true
var phase := 0
var gauge := 0.0
var stun := 0.0
var input_acc := 0.0
var last_dir := Vector2(99, 99)
var map_built := false
var move_target := Vector2.INF
var night: ColorRect # 술래 화면의 어둠
var cone: Node2D # 다른 사람에게 보이는 술래 손전등
var seeker_aim := 0.0
var shown_aim := 0.0
var mouse_t := -100.0
var marker: Node2D
var act_btn: Button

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
var banner_tween: Tween


func _ready() -> void:
	font = load("res://assets/fonts/Galmuri11.ttf")
	var tint := CanvasModulate.new()
	tint.color = Color(0.82, 0.84, 1.0)
	add_child(tint)
	var ground := Node2D.new()
	ground.name = "Ground"
	ground.draw.connect(_draw_ground.bind(ground))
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
	night.position = Vector2.ZERO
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
	cam = Camera2D.new()
	cam.limit_left = 0
	cam.limit_top = 0
	cam.limit_right = int(MapData.WORLD.x)
	cam.limit_bottom = int(MapData.WORLD.y)
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 6.0
	cam.position = MapData.CENTER
	add_child(cam)
	_build_hud()
	Net.round_started.connect(_on_round_started)
	Net.snapshot_received.connect(_on_snapshot)
	Net.event_received.connect(_on_event)


# ------------------------------------------------------------ 맵

func _draw_ground(g: Node2D) -> void:
	g.draw_texture_rect(Art.grass_tile(), Rect2(Vector2.ZERO, MapData.WORLD), true)
	var stone := Art.stone_tile()
	g.draw_texture_rect(stone, MapData.PATH_H, true)
	g.draw_texture_rect(stone, MapData.PATH_V, true)
	# 광장: 돌 타일 원형(16px 격자)
	var r := MapData.PLAZA_R
	var c := MapData.CENTER
	for y in range(int(c.y - r), int(c.y + r), 16):
		for x in range(int(c.x - r), int(c.x + r), 16):
			if Vector2(x + 8, y + 8).distance_to(c) < r:
				g.draw_texture(stone, Vector2(x, y))
	# 테두리
	for i in 96:
		var a := TAU * float(i) / 96.0
		var p := c + Vector2(cos(a), sin(a)) * r
		g.draw_rect(Rect2(p.floor() - Vector2(2, 2), Vector2(4, 4)), Color8(66, 62, 80))


func _build_map() -> void:
	if map_built:
		return
	map_built = true
	get_node("Ground").queue_redraw()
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


# ------------------------------------------------------------ 네트워크 이벤트

func _on_round_started(info: Dictionary) -> void:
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
	lbl_role.text = "술래" if role == "seeker" else ("도망자" if role == "hider" else "관전 중")
	lbl_role.add_theme_color_override("font_color", Color8(255, 110, 110) if role == "seeker" else Color8(140, 230, 160))
	lbl_left.text = "남은 도망자 %d" % int(info["hiders"])
	gauge_bg.visible = role == "hider"
	move_target = Vector2.INF
	act_btn.visible = role != "spectator"
	act_btn.text = "잡기!" if role == "seeker" else "흥 터뜨리기"
	if role == "seeker":
		lbl_hint.text = "이동: WASD/클릭 · 손전등: 마우스 · 잡기: 사람 클릭/[Space] · 어둠 속 반짝임을 노려라"
		_banner("당신은 술래! 춤추는 수상한 사람을 찾아라", Color8(255, 140, 120))
	elif role == "hider":
		lbl_hint.text = "손전등 밖 어둠이나 춤추는 사람 옆에서 터뜨리면 안전 · 흥 35%↑ [Space]"
		_banner("당신은 도망자! 군중 속 NPC인 척 하세요", Color8(140, 230, 160))
	else:
		lbl_hint.text = "이번 라운드는 관전 중이에요"
	night.visible = role == "seeker"
	cone.visible = role != "seeker"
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
	# 내 상태
	seeker_aim = float(me.get("aim", 0.0))
	var t := float(me["time"])
	lbl_time.text = "%02d:%02d" % [int(t) / 60, int(t) % 60]
	lbl_left.text = "남은 도망자 %d" % int(me["left"])
	if me.has("gauge"):
		gauge = float(me["gauge"])
		alive = bool(me["alive"])
		stun = float(me["stun"])
	var hiding := phase == GameServer.Phase.HIDING
	blind.visible = hiding and role == "seeker"
	if blind.visible:
		blind_lbl.text = "도망자들이 숨는 중...\n%d" % ceili(float(me["hide"]))
	if hiding and role == "hider":
		lbl_time.text = "숨는 시간 %d" % ceili(float(me["hide"]))
	_update_gauge()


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
		"party":
			_banner("파티 타임! 다들 흥이 넘친다 - 지금이 기회!", Color8(255, 170, 240))
		"catch":
			var p := Vector2(float(ev["x"]), float(ev["y"]))
			_fx_at("cartoon-pow", p + Vector2(0, -12))
			_fx_at("poof", p)
			_banner("잡았다! %s 탈락 (남은 %d)" % [String(ev["name"]), int(ev["left"])], Color8(255, 200, 90))
		"miss":
			var p2 := Vector2(float(ev["x"]), float(ev["y"]))
			_fx_at("collect-burst", p2)
			_banner("헛방! NPC였다... 술래 기절!", Color8(170, 200, 255))
		"caught":
			alive = false
			act_btn.visible = false
			_banner("잡혔다! 이제 술래를 관전합니다", Color8(255, 120, 120))
		"end":
			var w := String(ev["winner"])
			_banner("술래 승리!" if w == "seeker" else "도망자 승리!", Color8(255, 240, 120))


func _fx_at(fx_name: String, p: Vector2) -> void:
	var fx := FxPlayer.make(fx_name)
	fx.position = p
	fx_layer.add_child(fx)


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
	shown_aim = lerp_angle(shown_aim, seeker_aim, 1.0 - exp(-12.0 * delta))
	var sk: CharNode = chars.get(seeker_id)
	if sk != null:
		var mat := night.material as ShaderMaterial
		mat.set_shader_parameter("seeker_pos", sk.position)
		mat.set_shader_parameter("aim", shown_aim)
		cone.position = sk.position
		cone.rotation = shown_aim
		cone.queue_redraw()
	var aim := Vector2.ZERO
	if role == "seeker" and chars.has(my_id) and Time.get_ticks_msec() / 1000.0 - mouse_t < 2.5:
		aim = get_global_mouse_position() - (chars[my_id] as CharNode).position
	var dir := Vector2.ZERO
	if alive and role != "spectator":
		dir = Input.get_vector("move_left", "move_right", "move_up", "move_down")
		if dir != Vector2.ZERO:
			move_target = Vector2.INF
		elif move_target != Vector2.INF and chars.has(my_id):
			# 클릭/탭한 곳으로 걸어간다 (NPC처럼 직선으로)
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
		if input_acc >= 0.05 or dir != last_dir or aim != Vector2.ZERO:
			input_acc = 0.0
			last_dir = dir
			Net.send_input(dir, aim)


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not alive or role == "spectator":
		return
	if event is InputEventMouseMotion:
		mouse_t = Time.get_ticks_msec() / 1000.0
		return
	if event.is_action_pressed("action"):
		Net.send_action(0)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var mp := get_global_mouse_position()
		if role == "seeker":
			var best_id := 0
			var bd := 16.0
			for n: CharNode in chars.values():
				if not n.visible or n.id == my_id:
					continue
				var d := (n.position + Vector2(0, -11)).distance_to(mp)
				if d < bd:
					bd = d
					best_id = n.id
			if best_id != 0:
				Net.send_action(best_id)
				return
		# 캐릭터가 아니면 그 자리로 이동
		move_target = MapData.resolve(mp)


func _draw_cone() -> void:
	# 도망자 화면: 술래 손전등이 비추는 곳을 은은하게 표시
	var pts := PackedVector2Array([Vector2.ZERO])
	var n := 14
	for i in n + 1:
		var a := -MapData.CONE_HALF + 2.0 * MapData.CONE_HALF * float(i) / float(n)
		pts.append(Vector2.from_angle(a) * MapData.CONE_RANGE)
	cone.draw_colored_polygon(pts, Color(1.0, 0.9, 0.5, 0.13))
	cone.draw_polyline(pts + PackedVector2Array([Vector2.ZERO]), Color(1.0, 0.9, 0.5, 0.35), 1.0)


# ------------------------------------------------------------ HUD

func _mk_label(size_px: int, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_outline_color", Color8(20, 16, 28))
	l.add_theme_constant_override("outline_size", 4)
	l.horizontal_alignment = align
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
	hud.add_child(gauge_bg)
	gauge_fill = ColorRect.new()
	gauge_fill.color = Color8(255, 120, 200)
	gauge_fill.position = Vector2(2, 2)
	gauge_fill.size = Vector2(0, 8)
	gauge_bg.add_child(gauge_fill)
	gauge_lbl = _mk_label(11, HORIZONTAL_ALIGNMENT_CENTER)
	gauge_lbl.position = Vector2(-18, -16)
	gauge_lbl.size = Vector2(200, 14)
	gauge_bg.add_child(gauge_lbl)
	act_btn = Button.new()
	act_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	act_btn.position = Vector2(-112, -62)
	act_btn.size = Vector2(104, 28)
	act_btn.focus_mode = Control.FOCUS_NONE
	act_btn.pressed.connect(func() -> void:
		if alive and role != "spectator":
			Net.send_action(0))
	hud.add_child(act_btn)
	hud.visible = false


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
	elif g >= GameServer.EARLY_MIN:
		gauge_lbl.text = "흥 게이지 %d%%  [Space] 터뜨리기" % int(g)
	else:
		gauge_lbl.text = "흥 게이지 %d%%" % int(g)


func _banner(text: String, col: Color) -> void:
	lbl_banner.text = text
	lbl_banner.add_theme_color_override("font_color", col)
	if banner_tween != null:
		banner_tween.kill()
	lbl_banner.modulate.a = 1.0
	lbl_banner.scale = Vector2.ONE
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
