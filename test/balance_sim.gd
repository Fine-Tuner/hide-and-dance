extends SceneTree
## 밸런스 시뮬레이션 실행기. 오토로드(Net)를 먼저 올린 뒤 test/balance_runner.gd를 불러 돌린다.
## 실행: timeout 590 godot --headless --script test/balance_sim.gd -- [라운드수=4] [맵 이름...]


func _initialize() -> void:
	call_deferred("_go")


func _go() -> void:
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var runner: Node = (load("res://test/balance_runner.gd") as GDScript).new()
	root.add_child(runner)
