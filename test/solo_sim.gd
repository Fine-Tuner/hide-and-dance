extends SceneTree
## 헤드리스 자동 점검: 솔로 라운드를 빠르게 돌려 이벤트와 오류를 본다.
## 실행: godot --headless --script test/solo_sim.gd -- seeker|hider

var main: Node
var net: Node
var t := 0.0
var events := []
var snaps := 0

func _initialize() -> void:
	var role := "hider"
	var a := OS.get_cmdline_user_args()
	if a.size() > 0:
		role = a[0]
	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	net = root.get_node("Net")
	net.event_received.connect(func(ev: Dictionary) -> void:
		events.append(ev)
		print("[event] ", ev.get("type"), " ", ev.get("text", ""), " ", ev.get("winner", "")))
	net.snapshot_received.connect(func(_d: PackedInt32Array, _m: Dictionary) -> void: snaps += 1)
	Engine.time_scale = 10.0
	main.call_deferred("_solo", role)
	print("solo start as ", role)

func _process(delta: float) -> bool:
	t += delta
	# 술래면 가끔 근처를 잡아 본다, 도망자면 가끔 움직이고 터뜨린다
	if int(t * 10) % 7 == 0:
		net.send_input(Vector2(randf_range(-1, 1), randf_range(-1, 1)))
		net.send_action(0)
	for e in events:
		if e.get("type") == "end":
			print("ROUND END winner=", e["winner"], " snaps=", snaps, " t=", t)
			var w: Node = main.get("world")
			print("chars=", w.get("chars").size())
			return true
	if t > 200.0:
		print("TIMEOUT snaps=", snaps)
		return true
	return false
