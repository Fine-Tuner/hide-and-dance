extends RefCounted
class_name FxPlayer
## pixelfx에서 내보낸 스프라이트 시트를 AnimatedSprite2D로 재생한다.
## 시트 메타(fps, pivot, columns)는 FxDb에 있다.

static var _frames := {}


static func frames_for(fx_name: String) -> SpriteFrames:
	if _frames.has(fx_name):
		return _frames[fx_name]
	var m: Dictionary = FxDb.SHEETS[fx_name]
	var tex: Texture2D = load("res://assets/fx/%s.png" % fx_name)
	var sf := SpriteFrames.new()
	sf.remove_animation("default")
	sf.add_animation("play")
	sf.set_animation_speed("play", float(m["fps"]))
	sf.set_animation_loop("play", bool(m["loop"]))
	var w: int = m["w"]
	var h: int = m["h"]
	var cols: int = m["cols"]
	for i in int(m["frames"]):
		var at := AtlasTexture.new()
		at.atlas = tex
		at.region = Rect2((i % cols) * w, (i / cols) * h, w, h)
		sf.add_frame("play", at)
	_frames[fx_name] = sf
	return sf


## 이펙트 하나를 만든다. 원점(0,0)이 이펙트의 pivot(보통 발 위치)이 된다.
## 한 번 재생하는 효과는 끝나면 스스로 사라진다.
static func make(fx_name: String) -> AnimatedSprite2D:
	var m: Dictionary = FxDb.SHEETS[fx_name]
	var s := AnimatedSprite2D.new()
	s.sprite_frames = frames_for(fx_name)
	s.centered = false
	s.offset = Vector2(-float(m["px"]), -float(m["py"]))
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.animation = "play"
	if not bool(m["loop"]):
		s.animation_finished.connect(s.queue_free)
	s.play("play")
	return s
