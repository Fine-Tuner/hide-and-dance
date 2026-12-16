extends SceneTree
## 빌드 스크립트: scenes/main.tscn 생성. 실행: godot --headless --script scenes/build_main.gd

func _initialize() -> void:
	var root := Node.new()
	root.name = "Main"
	root.set_script(load("res://scripts/main.gd"))
	var packed := PackedScene.new()
	if packed.pack(root) != OK:
		push_error("pack 실패")
		quit(1)
		return
	var test := packed.instantiate()
	var ok := test.get_script() != null
	test.free()
	root.free()
	if not ok:
		push_error("스크립트가 저장되지 않음")
		quit(1)
		return
	ResourceSaver.save(packed, "res://scenes/main.tscn")
	print("main.tscn 저장 완료")
	quit(0)
