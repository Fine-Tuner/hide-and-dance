extends SceneTree
## QA 재현 프로브 실행기. 오토로드를 먼저 올린 뒤 test/qa_probe_runner.gd를 돌린다.
## 실행: timeout 200 godot --headless --script test/qa_probe.gd


func _initialize() -> void:
	call_deferred("_go")


func _go() -> void:
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	root.add_child((load("res://test/qa_probe_runner.gd") as GDScript).new())
