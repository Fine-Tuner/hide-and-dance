extends Node
## 진입점: 메뉴 → 로비 → 게임 → 결과. `-- --server` 인자로 실행하면 전용 서버가 된다.

var font: Font
var world: WorldView
var ui: CanvasLayer
var menu: Control
var lobby: Control
var result: Control
var name_edit: LineEdit
var url_edit: LineEdit
var code_edit: LineEdit
var rooms_box: VBoxContainer
var room_code_lbl: Label
var copy_btn: Button
var rooms_timer := 0.0
var boxes: Array[Control] = []
var help_lbl: Label
var sub_lbl: Label
var portrait := false
var status_lbl: Label
var lobby_list: Label
var lobby_status: Label
var start_btn: Button
var result_title: Label
var result_body: Label
var solo_box: HBoxContainer
var last_lobby := {}


func _ready() -> void:
	_setup_input()
	var args := OS.get_cmdline_user_args()
	if args.has("--server"):
		var port := Net.DEFAULT_PORT
		var pi := args.find("--port")
		if pi >= 0 and pi + 1 < args.size():
			port = int(args[pi + 1])
		var err := Net.host_dedicated(port)
		if err != OK:
			printerr("[server] 포트 %d 열기 실패: %s" % [port, error_string(err)])
			get_tree().quit(1)
			return
		print("[server] 숨바꼭질 댄스파티 서버 시작: ws://0.0.0.0:%d" % port)
		return

	font = load("res://assets/fonts/Galmuri11.ttf")
	var ff := font as FontFile
	if ff != null:
		# 픽셀 폰트: 안티에일리어싱 끄고 정수 위치에 찍는다
		ff.antialiasing = TextServer.FONT_ANTIALIASING_NONE
		ff.hinting = TextServer.HINTING_NONE
		ff.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED

	world = WorldView.new()
	world.visible = false
	add_child(world)
	ui = CanvasLayer.new()
	ui.layer = 10
	add_child(ui)
	_build_menu()
	_build_lobby()
	_build_result()
	_show(menu)

	Net.lobby_updated.connect(_on_lobby)
	Net.connect_failed.connect(_on_connect_failed)
	Net.connected_ok.connect(func() -> void: status_lbl.text = "연결됨! 로비 입장 중...")
	Net.round_started.connect(func(_i: Dictionary) -> void: _show(null))
	Net.event_received.connect(_on_event)
	Online.room_ready.connect(_on_room_ready)
	Online.room_failed.connect(func(m: String) -> void:
		Net.leave()
		_on_connect_failed(m))
	Online.room_closed.connect(func() -> void:
		Net.leave()
		_on_connect_failed("방장이 나가서 방이 닫혔어요"))
	Online.rooms_updated.connect(_on_rooms)
	Online.refresh_rooms()


func _setup_input() -> void:
	var binds := {
		"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
		"move_up": [KEY_W, KEY_UP], "move_down": [KEY_S, KEY_DOWN], "action": [KEY_SPACE, KEY_E], "run": [KEY_SHIFT],
	}
	for action: String in binds.keys():
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for k: int in binds[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)


# ------------------------------------------------------------ 화면 구성

func _panel(title_text: String) -> Dictionary:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(root)
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.03, 0.1, 0.86)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(400, 0)
	boxes.append(box)
	box.add_theme_constant_override("separation", 6)
	center.add_child(box)
	var t := Label.new()
	t.text = title_text
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 22)
	t.add_theme_color_override("font_color", Color8(255, 200, 240))
	t.add_theme_color_override("font_outline_color", Color8(60, 20, 70))
	t.add_theme_constant_override("outline_size", 6)
	box.add_child(t)
	return {"root": root, "box": box, "title": t}


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	var touch := DisplayServer.is_touchscreen_available() or OS.has_feature("web_android") or OS.has_feature("web_ios")
	b.custom_minimum_size = Vector2(0, 32 if touch else 22)
	b.pressed.connect(cb)
	return b


func _build_menu() -> void:
	var p := _panel("숨바꼭질 댄스파티")
	menu = p["root"]
	var box: VBoxContainer = p["box"]
	var sub := Label.new()
	sub.text = "NPC인 척 숨어라. 흥이 차오르면... 참을 수 없다!"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lbl = sub
	sub.add_theme_color_override("font_color", Color8(200, 200, 230))
	box.add_child(sub)
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "닉네임"
	name_edit.text = "손님%d" % (randi() % 900 + 100)
	name_edit.max_length = 10
	box.add_child(name_edit)
	# 인터넷 대전: 빠른 시작 / 방 만들기 / 코드로 참가
	var orow := HBoxContainer.new()
	orow.add_theme_constant_override("separation", 6)
	var q := _button("빠른 시작", func() -> void: _online("quick"))
	var h := _button("방 만들기", func() -> void: _online("host"))
	q.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	orow.add_child(q)
	orow.add_child(h)
	box.add_child(orow)
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 6)
	code_edit = LineEdit.new()
	code_edit.placeholder_text = "방 코드 (예: ABCD)"
	code_edit.max_length = 4
	code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_edit.custom_minimum_size.x = 90
	code_edit.text = _query("room").to_upper()
	crow.add_child(code_edit)
	crow.add_child(_button("코드로 참가", func() -> void: _online("join")))
	box.add_child(crow)
	rooms_box = VBoxContainer.new()
	rooms_box.add_theme_constant_override("separation", 2)
	rooms_box.custom_minimum_size.y = 40 # 방 목록이 늦게 와도 아래 버튼이 밀리지 않게
	box.add_child(rooms_box)
	# 직접 서버(전용 서버 테스트용): 주소에 ?server= 가 있을 때만 보인다
	var urow := HBoxContainer.new()
	urow.add_theme_constant_override("separation", 6)
	url_edit = LineEdit.new()
	url_edit.text = _default_server_url()
	url_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	urow.add_child(url_edit)
	urow.add_child(_button("직접 접속", _on_join))
	urow.visible = _query("server") != "" or not OS.has_feature("web")
	box.add_child(urow)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var b1 := _button("솔로: 술래 하기", func() -> void: _solo("seeker"))
	var b2 := _button("솔로: 도망자 하기", func() -> void: _solo("hider"))
	b1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(b1)
	row.add_child(b2)
	box.add_child(row)
	status_lbl = Label.new()
	status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_lbl.add_theme_color_override("font_color", Color8(255, 220, 120))
	status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(status_lbl)
	var help := Label.new()
	var touch := DisplayServer.is_touchscreen_available() or OS.has_feature("web_android") or OS.has_feature("web_ios")
	help.text = ("도망자: NPC인 척 걷고 멈추기. 흥 100%면 강제로 춤 폭발! 달리면 지쳐요.\n술래: 시야가 좁아요. 음악 소리를 쫓아가 탭해서 쏘기. NPC를 쏘면 기절." if touch
		else "도망자: NPC인 척 걷고 멈추기. 흥 100%면 강제로 춤 폭발! 달리면(Shift) 지쳐요.\n술래: 시야가 좁아요. 음악 소리를 쫓아가 클릭/Space로 쏘기. NPC를 쏘면 기절.")
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help_lbl = help
	help.add_theme_color_override("font_color", Color8(170, 170, 200))
	box.add_child(help)


func _build_lobby() -> void:
	var p := _panel("로비")
	lobby = p["root"]
	var box: VBoxContainer = p["box"]
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 6)
	room_code_lbl = Label.new()
	room_code_lbl.add_theme_color_override("font_color", Color8(255, 230, 140))
	room_code_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	crow.add_child(room_code_lbl)
	copy_btn = _button("초대 링크 복사", _copy_invite)
	crow.add_child(copy_btn)
	box.add_child(crow)
	lobby_list = Label.new()
	lobby_list.custom_minimum_size = Vector2(0, 120)
	lobby_list.add_theme_color_override("font_color", Color8(230, 230, 250))
	box.add_child(lobby_list)
	lobby_status = Label.new()
	lobby_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lobby_status.add_theme_color_override("font_color", Color8(255, 220, 120))
	box.add_child(lobby_status)
	start_btn = _button("게임 시작", func() -> void: Net.send_start())
	box.add_child(start_btn)
	box.add_child(_button("나가기", _to_menu))


func _build_result() -> void:
	var p := _panel("결과")
	result = p["root"]
	result_title = p["title"]
	var box: VBoxContainer = p["box"]
	result_body = Label.new()
	result_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_body.custom_minimum_size = Vector2(0, 110)
	result_body.add_theme_color_override("font_color", Color8(230, 230, 250))
	box.add_child(result_body)
	solo_box = HBoxContainer.new()
	solo_box.add_theme_constant_override("separation", 6)
	for pair: Array in [["다시: 술래", "seeker"], ["다시: 도망자", "hider"]]:
		var role: String = pair[1]
		var b := _button(pair[0], func() -> void: _solo(role))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		solo_box.add_child(b)
	box.add_child(solo_box)
	box.add_child(_button("메뉴로", _to_menu))


func _show(which: Control) -> void:
	for c: Control in [menu, lobby, result]:
		c.visible = c == which


# ------------------------------------------------------------ 동작

func _default_server_url() -> String:
	if OS.has_feature("web"):
		var q: Variant = JavaScriptBridge.eval("(new URLSearchParams(window.location.search).get('server') || '')")
		if q is String and String(q) != "":
			return String(q)
		var host: Variant = JavaScriptBridge.eval("String(window.location.hostname)")
		var proto: Variant = JavaScriptBridge.eval("String(window.location.protocol)")
		var h := String(host) if host is String and String(host) != "" else "127.0.0.1"
		var scheme := "wss" if proto is String and String(proto) == "https:" else "ws"
		return "%s://%s:%d" % [scheme, h, Net.DEFAULT_PORT]
	return "ws://127.0.0.1:%d" % Net.DEFAULT_PORT


func _query(key: String) -> String:
	if not OS.has_feature("web"):
		return ""
	var v: Variant = JavaScriptBridge.eval("(new URLSearchParams(window.location.search).get('%s') || '')" % key)
	return String(v) if v is String else ""


func _online(mode: String) -> void:
	Net.leave()
	world.clear_world()
	var nm := name_edit.text.strip_edges()
	Net.my_name = nm
	match mode:
		"quick":
			status_lbl.text = "방을 찾는 중..."
			Online.quick_play(nm)
		"host":
			status_lbl.text = "방을 만드는 중..."
			Online.host_room(nm)
		"join":
			var code := code_edit.text.strip_edges().to_upper()
			if code.length() != 4:
				status_lbl.text = "방 코드 4글자를 입력하세요"
				return
			status_lbl.text = "%s 방에 연결 중..." % code
			Online.join_room(code, nm)


func _on_room_ready() -> void:
	if Online.is_host:
		Net.start_online_host(name_edit.text.strip_edges())
	else:
		status_lbl.text = "방장과 연결됨! 로비 입장 중..."


func _on_rooms(list: Array) -> void:
	for c in rooms_box.get_children():
		c.queue_free()
	var shown := 0
	for r: Dictionary in list:
		if shown >= 4:
			break
		var code := String(r.get("code", ""))
		var txt := "%s  %s  (%d/%d)%s" % [code, r.get("name", ""), int(r.get("players", 1)), int(r.get("max", 8)), "  게임 중" if bool(r.get("playing", false)) else ""]
		var b := _button(txt, func() -> void:
			code_edit.text = code
			_online("join"))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		rooms_box.add_child(b)
		shown += 1
	if shown == 0:
		var l := Label.new()
		l.text = "열린 방이 없어요. 방을 만들고 코드를 동료에게 알려주세요"
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_color_override("font_color", Color8(150, 150, 180))
		rooms_box.add_child(l)


func _process(delta: float) -> void:
	if menu == null:
		return
	# 폰을 세로로 들면 화면 기준을 360x640으로 바꿔 캐릭터 크기를 그대로 유지한다
	var ws := DisplayServer.window_get_size()
	var p := ws.y > ws.x
	if p != portrait:
		portrait = p
		get_tree().root.content_scale_size = Vector2i(360, 640) if p else Vector2i(640, 360)
		for b: Control in boxes:
			b.custom_minimum_size.x = 330.0 if p else 400.0
	# 가로로 든 폰: 화면 높이가 낮으니 설명은 접고 간격을 줄인다
	var touch := DisplayServer.is_touchscreen_available() or OS.has_feature("web_android") or OS.has_feature("web_ios")
	var short := touch and not portrait
	if help_lbl != null:
		help_lbl.visible = not short
		sub_lbl.visible = not short
		for b: Control in boxes:
			b.add_theme_constant_override("separation", 3 if short else 6)
	if menu.visible:
		rooms_timer -= delta
		if rooms_timer <= 0.0:
			rooms_timer = 4.0
			Online.refresh_rooms()


func _invite_url() -> String:
	if not OS.has_feature("web"):
		return Online.room_code
	var base: Variant = JavaScriptBridge.eval("(window.location.origin + window.location.pathname)")
	return "%s?room=%s" % [String(base), Online.room_code]


func _copy_invite() -> void:
	DisplayServer.clipboard_set(_invite_url())
	copy_btn.text = "복사됨!"
	await get_tree().create_timer(1.5).timeout
	copy_btn.text = "초대 링크 복사"


func _on_join() -> void:
	status_lbl.text = "연결 중... %s" % url_edit.text
	Net.join(url_edit.text.strip_edges(), name_edit.text)


func _solo(role: String) -> void:
	world.clear_world()
	Net.start_solo(name_edit.text, role)


func _to_menu() -> void:
	Net.leave()
	world.clear_world()
	world.visible = false
	status_lbl.text = ""
	_show(menu)


func _on_connect_failed(reason: String) -> void:
	world.clear_world()
	world.visible = false
	status_lbl.text = reason
	_show(menu)


func _on_lobby(state: Dictionary) -> void:
	last_lobby = state
	if bool(state.get("solo", false)):
		return
	var lines: Array[String] = []
	for pl: Dictionary in state["players"]:
		var tag := " (방장)" if bool(pl["host"]) else ""
		var me := " ← 나" if int(pl["peer"]) == multiplayer.get_unique_id() else ""
		lines.append("· %s%s  %d점%s" % [pl["name"], tag, int(pl["score"]), me])
	lobby_list.text = "참가자 %d명\n%s" % [lines.size(), "\n".join(lines)]
	room_code_lbl.text = "방 코드: %s" % Online.room_code if Online.in_room else "직접 서버"
	copy_btn.visible = Online.in_room
	var am_host := int(state["host"]) == multiplayer.get_unique_id()
	start_btn.visible = am_host
	start_btn.disabled = lines.size() < 2
	if int(state["phase"]) != GameServer.Phase.LOBBY:
		lobby_status.text = "게임 진행 중... 다음 라운드부터 참가해요"
	elif am_host:
		lobby_status.text = "2명 이상이면 시작할 수 있어요" if lines.size() < 2 else "준비되면 시작을 누르세요!"
	else:
		lobby_status.text = "방장이 시작하기를 기다리는 중..."
	if int(state["phase"]) == GameServer.Phase.LOBBY or not world.visible:
		world.clear_world()
		world.visible = false
		_show(lobby)


func _on_event(ev: Dictionary) -> void:
	if String(ev.get("type", "")) != "end":
		return
	var w := String(ev["winner"])
	result_title.text = "술래 승리!" if w == "seeker" else "도망자 승리!"
	var survivors: Array = ev["survivors"]
	var lines: Array[String] = ["술래: %s" % ev["seeker"]]
	if survivors.is_empty():
		lines.append("모든 도망자가 잡혔어요")
	else:
		lines.append("살아남은 도망자: %s" % ", ".join(PackedStringArray(survivors)))
	var lob: Dictionary = ev["lobby"]
	if not bool(lob.get("solo", false)):
		lines.append("")
		for pl: Dictionary in lob["players"]:
			lines.append("%s  %d점" % [pl["name"], int(pl["score"])])
		lines.append("")
		lines.append("잠시 후 로비로 돌아갑니다")
	result_body.text = "\n".join(lines)
	solo_box.visible = Net.is_solo
	await get_tree().create_timer(1.6).timeout
	if result_title.text != "" and world.visible:
		_show(result)
