extends Node2D
class_name CharNode
## 화면 위 캐릭터 하나. 서버 스냅샷을 부드럽게 따라가고, 걷기/웃긴 행동 애니메이션과 pixelfx 이펙트를 그린다.

const HEAD_FX_Y := 15.0

var id := 0
var outfit := 0
var frames: Array[Texture2D] = []
var target := Vector2.ZERO
var facing := 1
var moving := false
var emote := 0
var emote_age := 0.0
var anim_t := 0.0
var seen := true
var running := false
var exhausted := false
var ally := false
var glint_spr: Sprite2D
var ally_dot: Node2D

var body: Node2D
var sprite: Sprite2D
var tag: Label
var fx_nodes: Array[Node2D] = []


func setup(p_id: int, p_outfit: int, pos: Vector2, label_text: String, font: Font, tag_color: Color) -> void:
	id = p_id
	outfit = p_outfit
	frames = Art.char_frames(outfit)
	position = pos
	target = pos
	anim_t = randf() * 4.0
	var sh := Sprite2D.new()
	sh.texture = Art.shadow()
	sh.position = Vector2(0, 0)
	add_child(sh)
	body = Node2D.new()
	add_child(body)
	sprite = Sprite2D.new()
	sprite.texture = frames[0]
	sprite.centered = false
	sprite.offset = Vector2(-8, -23)
	body.add_child(sprite)
	# 탈진하면 머리 위에 땀방울
	glint_spr = Sprite2D.new()
	glint_spr.texture = Art.sweat()
	glint_spr.position = Vector2(6, -24)
	glint_spr.z_index = 20
	glint_spr.visible = false
	add_child(glint_spr)
	# 도망자 화면의 동료 표시 (발밑 초록 점)
	ally_dot = Node2D.new()
	ally_dot.z_index = 1
	ally_dot.visible = false
	ally_dot.draw.connect(func() -> void:
		ally_dot.draw_rect(Rect2(-3, 1, 6, 2), Color8(90, 240, 130))
		ally_dot.draw_rect(Rect2(-1, 0, 2, 4), Color8(90, 240, 130)))
	add_child(ally_dot)
	if label_text != "":
		tag = Label.new()
		tag.text = label_text
		tag.add_theme_font_override("font", font)
		tag.add_theme_font_size_override("font_size", 11)
		tag.add_theme_color_override("font_color", tag_color)
		tag.add_theme_color_override("font_outline_color", Color8(20, 16, 28))
		tag.add_theme_constant_override("outline_size", 3)
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tag.size = Vector2(60, 14)
		tag.position = Vector2(-30, -40)
		tag.z_index = 20
		add_child(tag)


func apply_state(pos: Vector2, p_facing: int, p_moving: bool, p_emote: int, p_running: bool = false, p_exhausted: bool = false, p_ally: bool = false) -> void:
	target = pos
	facing = p_facing
	moving = p_moving
	if p_emote != emote:
		_set_emote(p_emote)
	running = p_running
	exhausted = p_exhausted
	ally = p_ally
	ally_dot.visible = ally
	if not seen:
		position = pos
		seen = true
		visible = true


func _set_emote(e: int) -> void:
	for n: Node2D in fx_nodes:
		if is_instance_valid(n):
			# 한 번 재생 효과는 끝까지 두고, 반복 효과만 지운다
			var a := n as AnimatedSprite2D
			if a != null and a.sprite_frames.get_animation_loop("play"):
				a.queue_free()
	fx_nodes.clear()
	emote = e
	emote_age = 0.0
	body.rotation = 0.0
	body.position = Vector2.ZERO
	body.scale = Vector2.ONE
	if e == 0 or not Emotes.INFO.has(e):
		return
	var info: Dictionary = Emotes.INFO[e]
	for fx_name: String in info["fx"]:
		var fx := FxPlayer.make(fx_name)
		if bool(info["fx_head"]):
			fx.position = Vector2(0, HEAD_FX_Y)
		fx.z_index = 2
		add_child(fx)
		fx_nodes.append(fx)


func _process(delta: float) -> void:
	position = position.lerp(target, 1.0 - exp(-14.0 * delta))
	if position.distance_to(target) > 60.0:
		position = target
	anim_t += delta
	emote_age += delta
	sprite.flip_h = facing < 0
	if emote == 0:
		body.rotation = 0.0
		body.position = Vector2.ZERO
	var f := 0
	if moving:
		f = 2 + int(anim_t * (14.0 if running else (5.0 if exhausted else 8.0))) % 4
	else:
		f = int(anim_t * 1.6) % 2
	match emote:
		Emotes.DANCE:
			var beat := emote_age * 4.0
			body.position.y = -absf(sin(beat * PI)) * 4.0
			body.rotation = sin(beat * PI) * 0.18
			sprite.flip_h = int(beat) % 2 == 0
			f = 2 + int(beat * 2.0) % 4
		Emotes.WHIRLWIND, Emotes.FIRE_SPIN:
			sprite.flip_h = int(emote_age * 16.0) % 2 == 0
			body.scale = Vector2(1.0 + 0.15 * sin(emote_age * 30.0), 1.0)
			body.position.y = -2.0 - absf(sin(emote_age * 8.0)) * 2.0
			f = 2 + int(emote_age * 16.0) % 4
		Emotes.FIREWORK:
			var k := clampf(emote_age / 0.5, 0.0, 1.0)
			body.position.y = -sin(k * PI) * 10.0
			body.scale = Vector2(1.0 + 0.2 * (1.0 - k), 1.0 - 0.15 * (1.0 - k)) if emote_age > 0.5 else Vector2.ONE
		Emotes.HEARTS:
			body.rotation = sin(emote_age * 5.0) * 0.2
			body.position.y = -absf(sin(emote_age * 5.0)) * 2.0
		Emotes.CONFUSED:
			body.rotation = sin(emote_age * 7.0) * 0.25
			sprite.flip_h = int(emote_age * 3.0) % 2 == 0
		Emotes.STUNNED:
			body.rotation = 0.35 * sin(emote_age * 3.0)
			body.position.y = 1.0
	sprite.texture = frames[f]
	glint_spr.visible = exhausted
	if exhausted:
		glint_spr.position = Vector2(6, -24.0 + fmod(anim_t * 10.0, 6.0))
		body.rotation = sin(anim_t * 4.0) * 0.06
	elif running and emote == 0:
		body.rotation = 0.12 * float(facing)


func vanish() -> void:
	_set_emote(0)
	visible = false
	seen = false
