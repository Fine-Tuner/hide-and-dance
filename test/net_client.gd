extends SceneTree
## 헤드리스 멀티 점검용 클라이언트. 실행: godot --headless --script test/net_client.gd -- <이름> <start|wait>

var main: Node
var net: Node
var t := 0.0
var started := false
var role := ""
var my_name := "bot"
var mode := "wait"
var got_end := false

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	my_name = a[0]
	mode = a[1]
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	net = root.get_node("Net")
	net.lobby_updated.connect(func(st: Dictionary) -> void:
		print(my_name, " lobby players=", st["players"].size(), " phase=", st["phase"])
		if not started and int(st["host"]) == net.multiplayer.get_unique_id() and st["players"].size() >= 2 and int(st["phase"]) == 0:
			started = true
			net.send_start())
	net.round_started.connect(func(info: Dictionary) -> void:
		role = info["role"]
		print(my_name, " round start role=", role, " ents=", info["ents"].size()))
	net.event_received.connect(func(ev: Dictionary) -> void:
		if ev.get("type") != "msg":
			print(my_name, " event ", ev.get("type"), " ", ev.get("winner", ""))
		if ev.get("type") == "end":
			got_end = true)
	net.connect_failed.connect(func(r: String) -> void: print(my_name, " FAIL ", r))
	Engine.time_scale = 1.0
	net.call_deferred("join", "ws://127.0.0.1:9080", my_name)

func _process(delta: float) -> bool:
	t += delta
	if role != "" and int(t * 4) % 3 == 0:
		net.send_input(Vector2(randf_range(-1, 1), randf_range(-1, 1)))
		if role == "seeker":
			net.send_action(0)
	if got_end or t > 200.0:
		print(my_name, " done t=", int(t), " role=", role)
		return true
	return false
