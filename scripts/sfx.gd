extends Node
## 효과음 (오토로드 "Sfx"). 소리 파일 없이 코드로 파형을 만들어 쓴다.

const RATE := 22050

var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	for i in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_streams["shot"] = _make(0.22, func(t: float, rng: RandomNumberGenerator) -> float:
		var n := rng.randf_range(-1.0, 1.0) * exp(-t * 26.0)
		var thump := sin(TAU * 70.0 * t) * exp(-t * 18.0)
		return clampf(n * 0.9 + thump * 0.8, -1.0, 1.0))
	_streams["hit"] = _make(0.28, func(t: float, _r: RandomNumberGenerator) -> float:
		var f := lerpf(900.0, 180.0, minf(1.0, t / 0.2))
		return sin(TAU * f * t) * exp(-t * 9.0) * 0.8)
	_streams["stun"] = _make(0.6, func(t: float, _r: RandomNumberGenerator) -> float:
		var f := lerpf(520.0, 140.0, t / 0.6) + sin(t * 60.0) * 30.0
		return signf(sin(TAU * f * t)) * 0.25 * exp(-t * 2.5))
	_streams["music"] = _make(0.72, func(t: float, _r: RandomNumberGenerator) -> float:
		var notes := [523.25, 659.25, 783.99, 1046.5]
		var i := mini(3, int(t / 0.16))
		var lt := t - i * 0.16
		return signf(sin(TAU * notes[i] * t)) * 0.22 * exp(-lt * 7.0))
	_streams["heart"] = _make(0.42, func(t: float, _r: RandomNumberGenerator) -> float:
		var a := sin(TAU * 55.0 * t) * exp(-t * 30.0)
		var t2 := t - 0.18
		var b := sin(TAU * 48.0 * t2) * exp(-t2 * 26.0) * 0.8 if t2 > 0.0 else 0.0
		return clampf((a + b) * 1.4, -1.0, 1.0))
	_streams["breath"] = _make(0.7, func(t: float, rng: RandomNumberGenerator) -> float:
		var env := sin(PI * fmod(t, 0.35) / 0.35)
		return rng.randf_range(-1.0, 1.0) * env * 0.18)
	_streams["alarm"] = _make(0.9, func(t: float, _r: RandomNumberGenerator) -> float:
		var on := fmod(t, 0.3) < 0.18
		return signf(sin(TAU * 880.0 * t)) * 0.2 if on else 0.0)
	_streams["go"] = _make(0.5, func(t: float, _r: RandomNumberGenerator) -> float:
		var f := lerpf(700.0, 1400.0, t / 0.5)
		return sin(TAU * f * t) * 0.3 * minf(1.0, (0.5 - t) * 8.0))


func _make(seconds: float, wave: Callable) -> AudioStreamWAV:
	var n := int(seconds * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in n:
		var v: float = wave.call(float(i) / RATE, rng)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	return s


## 소리 내기. volume 0~1 (거리 감쇠 등)
func play(sound: String, volume: float = 1.0, pitch: float = 1.0) -> void:
	if not _streams.has(sound) or volume <= 0.02:
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _streams[sound]
	p.volume_db = linear_to_db(clampf(volume, 0.0, 1.0)) - 4.0
	p.pitch_scale = pitch
	p.play()
